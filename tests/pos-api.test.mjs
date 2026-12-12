import assert from "node:assert/strict";
import { branchAccessCases } from "./branch-access-cases.mjs";
import { businessTypesCases } from "./business-types-cases.mjs";
import { employeeManagementCases } from "./employee-management-cases.mjs";
import { employeePayrollCases, seedLegacyPayroll, verifyLegacyPayroll, seedPayrollClaimBackfill, verifyPayrollClaimBackfill } from "./employee-payroll-cases.mjs";
import { employeeAttendanceCases } from "./employee-attendance-cases.mjs";
import { employeeShiftAssignmentCases } from "./employee-shift-assignment-cases.mjs";
import { spaCommissionCases } from "./spa-commission-cases.mjs";
import { saleProductCommissionCases } from "./sale-product-commission-cases.mjs";
import { execFile } from "node:child_process";
import { createHash, createHmac, generateKeyPairSync, pbkdf2Sync, randomBytes, randomUUID, sign } from "node:crypto";
import { mkdir, readdir, readFile } from "node:fs/promises";
import { createRequire } from "node:module";
import { resolve } from "node:path";
import { after, before, beforeEach, test } from "node:test";
import { fileURLToPath } from "node:url";
import { promisify } from "node:util";
import { customerCreditCases } from './customer-credit-cases.mjs';
import { currencyExchangeCases } from './currency-exchange-cases.mjs';
import { managedProductPricesCases } from './managed-product-prices-cases.mjs';
import { productServiceCases } from './product-service-cases.mjs';

const root = fileURLToPath(new URL("../", import.meta.url));
const require = createRequire(
  new URL("../apps/control/package.json", import.meta.url),
);
const { build } = require("esbuild");
const { Miniflare, convertV4MiniflareOptions } = require("miniflare");
const directory = resolve(process.env.POS_API_TEST_DIR ?? resolve(root, ".wrangler/pos-api-tests"));
process.env.WRANGLER_SEND_METRICS = "false";
process.env.WRANGLER_LOG_PATH = resolve(directory, "wrangler.log");
const { unstable_splitSqlQuery: splitSql } = require("wrangler");
const prefix = "/api/integrations/pos/v1";
const setup = "/api/admin/pos";
const pepper = "isolated-pos-api-pepper-long-enough";
const version = "client-pbkdf2-sha256-v1";
const exec = promisify(execFile);
let runtime;
let db;
let admin;
let discovery;
let cash;
let cashKHR;
let qr;
let main;
let defaultSeriesConfig={};

// Each test gets its own login-throttle window in this isolated database.
// Otherwise a fast full-suite run can exhaust the shared localhost IP bucket.
beforeEach(async () => {
  await db.batch([db.prepare("DELETE FROM pos_login_limits"), db.prepare("DELETE FROM auth_login_limits")]);
});

const prepare = (query, ...params) => db.prepare(query).bind(...params);
productServiceCases({ test, assert, prepare, fixture: (...args) => saleTypeFixture(...args), request, status, start: (...args) => start(...args), read: (...args) => read(...args) });
managedProductPricesCases({ test, assert, prepare, fixture: (...args) => saleTypeFixture(...args), request, status });
branchAccessCases({ test, assert, prepare, fixture: (...args) => saleTypeFixture(...args), request, status, setup, account, emailFor: (...args) => emailFor(...args), proofFor: (...args) => proofFor(...args), version, start: (...args) => start(...args), write: (...args) => write(...args), randomUUID });
businessTypesCases({ test, assert, prepare, fixture: (...args) => saleTypeFixture(...args), request, status, randomUUID, proofFor: (...args) => proofFor(...args), version, runtime: () => runtime, start: (...args) => start(...args), read: (...args) => read(...args) });
customerCreditCases({ test, assert, prepare, db: () => db, fixture: (...args) => saleTypeFixture(...args), request, status, setup, randomUUID, account, login, start: (...args) => start(...args), write: (...args) => write(...args), read: (...args) => read(...args) });
const proofFor = (email) =>
  pbkdf2Sync(
    "fixture-password",
    `angkor-emenu:${version}:${email}`,
    120_000,
    32,
    "sha256",
  ).toString("hex");
const emailFor = (user) => `${user}@example.test`;
const employeeAdminLogin = async user => {
  const email = emailFor(user);
  return (await status(await request("/api/auth/login", null, "POST", { email, passwordProof: proofFor(email), authVersion: version }), 200)).token;
};
employeeManagementCases({ test, assert, prepare, request, status, account, runtime: () => runtime, adminLogin: employeeAdminLogin });
employeePayrollCases({ test, assert, prepare, request, status, account, fixture: saleTypeFixture, adminLogin: employeeAdminLogin,
  batch: (statements) => db.batch(statements) });
employeeAttendanceCases({ test, assert, prepare, request, status, account, adminLogin: employeeAdminLogin });
employeeShiftAssignmentCases({ test, assert, prepare, request, status, account, adminLogin: employeeAdminLogin });
spaCommissionCases({ test, assert, prepare, request, status, account, adminLogin: employeeAdminLogin });
saleProductCommissionCases({ test, assert, prepare, request, status, account, randomUUID, runtime: () => runtime, adminLogin: employeeAdminLogin, fixture: (...args) => saleTypeFixture(...args), start: (...args) => start(...args), read: (...args) => read(...args), write: (...args) => write(...args) });
currencyExchangeCases({ test, assert, prepare, fixture: (...args) => saleTypeFixture(...args), request, status, setup, randomUUID,
  start: (...args) => start(...args), write: (...args) => write(...args), read: (...args) => read(...args),
  closeShift: (...args) => closeShift(...args), reconciliation: (...args) => reconciliation(...args), account, login, proofFor, emailFor, runtime: () => runtime });

async function account(user, business, role) {
  const email = emailFor(user);
  const salt = randomUUID().replaceAll("-", "");
  const hash = createHmac("sha256", pepper)
    .update(`${version}:${salt}:${proofFor(email)}`)
    .digest("hex");
  await db.batch([
    prepare(
      "INSERT INTO users (id,email,display_name,password_hash,password_salt) VALUES (?,?,?,?,?)",
      user,
      email,
      user,
      hash,
      `${version}$${salt}`,
    ),
    prepare(
      "INSERT INTO memberships (user_id,business_id,role) VALUES (?,?,?)",
      user,
      business,
      role,
    ),
  ]);
}

async function request(path, token, method = "GET", body, key, headers = {}) {
  return runtime.dispatchFetch("http://localhost" + path, {
    method,
    headers: {
      ...(token ? { authorization: "Bearer " + token } : {}),
      ...(body !== undefined ? { "content-type": "application/json" } : {}),
      ...(key ? { "idempotency-key": key } : {}),
      ...headers,
    },
    ...(body === undefined ? {} : { body: JSON.stringify(body) }),
  });
}

async function status(response, expected) {
  const data = await response.json();
  assert.equal(response.status, expected, JSON.stringify(data));
  return data;
}

async function login(user, slug = "cafe") {
  const email = emailFor(user);
  const result = await status(
    await request(prefix + "/auth/login", null, "POST", {
      business_slug: slug,
      email,
      password_proof: proofFor(email),
      auth_version: version,
    }),
    200,
  );
  return result.token;
}

const read = async (token, path, expected = 200) =>
  status(await request(prefix + path, token), expected);
const write = async (
  token,
  path,
  body,
  expected = 201,
  key = randomUUID(),
  method = "POST",
) => status(await request(prefix + path, token, method, body, key), expected);
const adminWrite = async (path, method, body, expected = 201, token = admin) =>
  status(await request(setup + path, token, method, body), expected);
async function listedProfile(id, token = discovery) {
  for (let page = 1; ; page++) {
    const result = await read(token, "/profiles?page_size=100&page=" + page);
    const profile = result.profiles.find(row => row.id === id);
    if (profile) return profile;
    if (!result.has_more) assert.fail("Available profile was not listed: " + id);
  }
}

const profileConfig = (overrides) => ({
  ...defaultSeriesConfig,
  table_mode: "optional",
  payment_types: [
    { id: cash, currency: "USD" },
    { id: cashKHR, currency: "KHR" },
    { id: qr, currency: "USD" },
  ],
  default_payment_type_id: cash,
  ...overrides,
});
async function newProfile(name, config, branch = main) {
  return adminWrite("/profiles", "POST", {
    name,
    branch_id: branch,
    config: profileConfig(config),
  });
}
const start = async (profile, token = discovery) =>
  (
    await status(
      await request(prefix + "/sessions", token, "POST", {
        profile_id: profile.id,
      }),
      201,
    )
  ).token;
const coffee = (quantity = 1, overrides = {}) => ({
  product_id: "coffee",
  quantity,
  ...overrides,
});
const compoundTax = {
  id: "compound",
  tax_name: "Compound tax",
  tax_mode: "exclusive",
  tax_1_name: "Tax 1",
  tax_1_rate: 10,
  calculate_tax_1_after_discount: true,
  tax_2_name: "Tax 2",
  tax_2_rate: 5,
  calculate_tax_2_after_adding_tax_1: true,
  calculate_tax_2_after_discount: false,
  tax_3_name: "Tax 3",
  tax_3_rate: 2,
  calculate_tax_3_after_adding_tax_1: true,
  calculate_tax_3_after_adding_tax_2: true,
  calculate_tax_3_after_discount: true,
};
const discountedLine = {
  subtotal_minor: 1004, discount_minor: 104,
  tax_1_amount: 90, tax_2_amount: 55, tax_3_amount: 21,
  tax_minor: 166, total_tax_amount: 166, total_minor: 1066, total_amount: 1066,
};
const cashPayment = (amount, currency = "USD", overrides = {}) => ({
  payment_type_id: currency === "KHR" ? cashKHR : cash,
  currency,
  amount_minor: amount,
  ...overrides,
});
const closeShift = (token, shift, preview, expected = 200) =>
  write(
    token,
    `/cashier-shifts/${shift.id}/close`,
    {
      activity_revision: preview.activity_revision,
      acknowledged_pending_bill_ids: preview.pending_bill_ids ?? [],
      counts: preview.counts.map((row) => ({
        payment_type_id: row.payment_type_id,
        currency: row.currency,
        declared_minor: Math.max(0, row.expected_minor),
      })),
    },
    expected,
  );
const reconciliation = (token, shift) =>
  read(token, `/cashier-shifts/${shift.id}/reconciliation`);

before(async () => {
  await mkdir(directory, { recursive: true });
  const bundle = resolve(directory, "worker.mjs");
  await build({
    entryPoints: [resolve(root, "tests/fixtures/catalog-read-probe.mjs")],
    outfile: bundle,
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
          scriptPath: bundle,
          compatibilityDate: "2026-09-01",
          d1Databases: { DB: "isolated-pos-api-tests" },
          durableObjects: { ORDER_EVENTS: { className: "OrderEvents", useSQLite: true } },
          r2Buckets: ["MEDIA", "SALE_ATTACHMENTS"],
          kvNamespaces: ["CATALOG_CACHE"],
          bindings: {
            ALLOWED_ORIGINS: "https://admin.test",
            POS_ALLOWED_ORIGINS: "https://pos.test",
            AUTH_PEPPER: pepper,
            PUBLIC_ASSET_BASE: "https://assets.test",
            PUBLIC_MEDIA_BASE: "https://media.test",
          },
        },
        {
          name: "sidebar-test",
          modules: true,
          compatibilityDate: "2026-09-01",
          serviceBindings: { ADMIN: { name: "control", entrypoint: "SuperAdminService" } },
          script: `export default {async fetch(request,env){
            const input=await request.json();
            const result=input.action==='detail'
              ? await env.ADMIN.businessDetail(input.actor??'super@example.test',input.business)
              : input.action==='business-type'
                ? await env.ADMIN.setBusinessType(input.actor??'super@example.test',input.business,input.settings)
              : input.action==='branches'
                ? await env.ADMIN.businessBranches(input.actor??'super@example.test',input.business,input.branch??null,input.settings??null)
              : input.action==='create-business'
                ? await env.ADMIN.createBusiness(input.actor??'super@example.test',input.settings)
              : input.action==='pos-features'
                ? await env.ADMIN.branchPosFeatures(input.actor??'super@example.test',input.business,input.branch,input.settings??null)
              : input.action==='support'
                ? await env.ADMIN.createSupportSession(input.actor??'super@example.test',input.business)
                : await env.ADMIN.updateBusinessControlPages(input.actor??'super@example.test',input.business,input.settings);
            return Response.json(result.ok?result.data:{error:result.error},{status:result.ok?200:result.status});
          }}`,
        },
      ],
    }),
  );
  db = await runtime.getD1Database("DB", "control");
  const migrations = resolve(root, "apps/control/migrations");
  let legacyToken;
  for (const name of (await readdir(migrations))
    .filter((file) => file.endsWith(".sql"))
    .sort()) {
    if (name.startsWith("0063_")) {
      await db.batch([
        prepare(
          "INSERT INTO businesses(id,name,slug,timezone,currency,secondary_exchange_rate) VALUES ('cafe','Cafe','cafe','Asia/Phnom_Penh','USD',4000)",
        ),
        prepare(
          "INSERT INTO businesses(id,name,slug) VALUES ('other','Other','other')",
        ),
        prepare(
          "INSERT INTO branches(id,business_id,slug,name) VALUES ('other-branch','cafe','other-branch','Other branch')",
        ),
      ]);
    }
    if (name.startsWith("0064_")) {
      await account("owner", "cafe", "owner");
      legacyToken = "possession_" + randomBytes(32).toString("hex");
      await prepare(
        `INSERT INTO pos_sessions(token_hash,business_id,user_id,credential_version,expires_at)
          SELECT ?,'cafe',id,password_salt,unixepoch()+900 FROM users WHERE id='owner'`,
        createHash("sha256").update(legacyToken).digest("hex"),
      ).run();
    }
    if (name.startsWith("0066_")) await account("cashier", "cafe", "editor");
    if (name === "0073_pos_defaults_off.sql") {
      await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",
        JSON.stringify(["catalog", "posProfiles"])).run();
    }
    if (name === "0076_pos_profile_payment_currency.sql") {
      const active = { payment_types: [{ id: "legacy-cash", currencies: ["KHR", "USD"], allow_cash_float: true }] };
      const pending = { payment_types: [{ id: "legacy-cash", currencies: ["KHR"] }] };
      await prepare(`INSERT INTO pos_profiles(id,business_id,branch_id,name,config_json,pending_config_json)
        SELECT 'payment-migration','cafe',id,'Legacy profile',?,? FROM branches WHERE business_id='cafe' AND is_default=1`,
        JSON.stringify(active), JSON.stringify(pending)).run();
    }
    if (name === "0080_pos_customers.sql") {
      await prepare("INSERT INTO pos_customers(id,business_id,name) VALUES ('legacy-customer','cafe','Legacy Customer')").run();
    }
    if (name === "0108_printer_type.sql") {
      await prepare("INSERT INTO printers(id,business_id,printer_name,group_item_by) VALUES ('printer-migration','cafe','Existing kitchen printer','Quantity')").run();
    }
    if (name === "0109_product_quantity_price_options.sql") {
      await prepare("INSERT INTO categories(id,business_id,name,slug) VALUES ('quantity-migration-category','cafe','Migration category','quantity-migration-category')").run();
      await prepare(`INSERT INTO products(id,business_id,category_id,name,slug,price_cents,allow_discount,allow_change_price,is_open_product,allow_free)
        VALUES ('quantity-migration-product','cafe','quantity-migration-category','Existing product','quantity-migration-product',2.25,0,0,1,0)`).run();
    }
    if (name === "0111_sale_types.sql") {
      await prepare(`INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,
        secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,
        receipt_json,created_at,created_by,updated_at,updated_by)
        SELECT 'sale-type-migration','cafe',branch_id,id,'paid','2026-01-01','USD','4000','disabled',0,100,0,100,
          'legacy-customer','Legacy Customer','{}','2026-01-01T00:00:00Z','owner','2026-01-01T00:00:00Z','owner'
        FROM pos_profiles WHERE id='payment-migration'`).run();
    }
    if(name==="0113_managed_document_series.sql") {
      await prepare("UPDATE branches SET document_series_json=?,document_series_revision=3 WHERE id=(SELECT branch_id FROM pos_profiles WHERE id='payment-migration')",JSON.stringify({working_day:{pattern:"OLD-WD-{YYYY}-",digits:5},cashier_shift:{pattern:"OLD-SH-",digits:4},sale:{pattern:"OLD-INV-{YYYYMM}-",digits:6}})).run();
      await prepare("INSERT INTO pos_document_ranges(id,branch_id,profile_id,kind,period,prefix,digits,first_value,last_value) SELECT 'legacy-number-range',branch_id,id,'sale','202611','OLD-INV-202611-',6,1,256 FROM pos_profiles WHERE id='payment-migration'").run();
      await prepare("UPDATE sales SET document_number='OLD-INV-202611-000001' WHERE id='sale-type-migration'").run();
    }
    if(name==="0116_label_printer.sql"){
      await prepare("INSERT INTO printers(id,business_id,printer_name,printer_type,group_item_by) VALUES ('label-migration-kot','cafe','Existing linked kitchen','KOT Printer','Order')").run();
      await prepare("INSERT INTO product_printers(business_id,product_id,printer_id) VALUES ('cafe','quantity-migration-product','label-migration-kot')").run();
    }
    if (name === '0137_customer_credit.sql') {
      await db.batch([
        prepare("INSERT INTO businesses(id,name,slug,currency) VALUES ('credit-backfill','Credit backfill','credit-backfill','USD')"),
        prepare("INSERT INTO pos_customers(id,business_id,name) VALUES ('credit-backfill-customer','credit-backfill','Legacy account customer')"),
        prepare("INSERT INTO pos_payment_types(id,business_id,name,kind,currency,payment_type_group) VALUES ('credit-backfill-account','credit-backfill','Account','other','USD','On Account'),('credit-backfill-foc','credit-backfill','Complimentary','other','USD','FOC')"),
        prepare(`INSERT INTO sales(id,business_id,branch_id,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,
          subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,created_by,updated_at,updated_by,origin)
          SELECT 'credit-backfill-sale','credit-backfill',id,'paid','2026-01-01','USD','4000','disabled',0,1000,0,1000,'credit-backfill-customer','Legacy account customer','{}','2026-01-01T00:00:00Z','owner','2026-01-01T00:00:00Z','owner','admin'
          FROM branches WHERE business_id='credit-backfill' AND is_default=1`),
        prepare("INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor) VALUES ('credit-backfill-one','credit-backfill-sale',1,'credit-backfill-account','Account','other','USD','tender',600),('credit-backfill-two','credit-backfill-sale',2,'credit-backfill-foc','Complimentary','other','USD','tender',400)"),
      ]);
    }
    if (name === "0183_payroll_commission_totals.sql") await seedLegacyPayroll(db, prepare);
    if (name === "0190_payroll_review_history.sql") {
      await prepare(`INSERT INTO payroll_run
        (id,business_id,period_start,period_end,timezone,settlement_start,settlement_end,created_at,revision,
          submitted_at,submitted_by,submitted_revision,approved_at,approved_by,approved_revision)
        VALUES ('legacy-reviewed-payroll','cafe','2026-08-01','2026-09-01','UTC','2026-08-01T00:00:00Z',
          '2026-09-01T00:00:00Z','2026-09-02T00:00:00Z',3,'2026-09-03T00:00:00Z','owner',3,'2026-09-04T00:00:00Z','owner',3)`).run();
    }
    if (name === "0195_payroll_commission_claims.sql") await seedPayrollClaimBackfill(db, prepare);
    const statements = splitSql(
      await readFile(resolve(migrations, name), "utf8"),
    );
    await db.batch(statements.map((query) => db.prepare(query)));
    if (name === "0186_payroll_run_branches.sql") await verifyLegacyPayroll(db, prepare, assert);
    if (name === "0195_payroll_commission_claims.sql") await verifyPayrollClaimBackfill(db, prepare, assert);
    if (name === "0190_payroll_review_history.sql") {
      const history = JSON.parse(await prepare(
        "SELECT history_json FROM payroll_run WHERE id='legacy-reviewed-payroll'",
      ).first("history_json"));
      assert.deepEqual(history.map(({ action, actorId, revision }) => [action, actorId, revision]),
        [["submit", "owner", 3], ["approve", "owner", 3]]);
      assert.ok(history.every(({ actorName, note, changes }) => actorName && note === null && !changes.length));
      await prepare("DELETE FROM payroll_run WHERE id='legacy-reviewed-payroll'").run();
    }
  }
  assert.deepEqual(await prepare("SELECT * FROM printers WHERE id='printer-migration'").first(), {
    id: "printer-migration", business_id: "cafe", printer_name: "Existing kitchen printer",
    printer_type: "Receipt Printer", group_item_by: "Quantity",
  }, "existing printers keep their ID, business, name and grouping after the type migration");
  assert.deepEqual((await prepare("SELECT business_id,product_id,printer_id FROM product_printers WHERE printer_id='label-migration-kot'").all()).results,[{business_id:"cafe",product_id:"quantity-migration-product",printer_id:"label-migration-kot"}],"label printer migration preserves KOT product links");
  assert.deepEqual((await prepare("PRAGMA foreign_key_check('product_printers')").all()).results,[]);
  await assert.rejects(prepare("UPDATE printers SET printer_type='Label Printer',group_item_by='Quantity' WHERE id='label-migration-kot'").run(),/PRODUCT_PRINTER_REQUIRES_KOT/);
  await prepare("DELETE FROM product_printers WHERE printer_id='label-migration-kot'").run();
  await prepare("DELETE FROM printers WHERE id='label-migration-kot'").run();
  await prepare("DELETE FROM printers WHERE id='printer-migration'").run();
  assert.deepEqual(await prepare(`SELECT allow_append_quantity,is_open_quantity,is_open_price,allow_send_to_kitchen,
    allow_discount,allow_change_price,is_open_product,allow_free FROM products WHERE id='quantity-migration-product'`).first(), {
    allow_append_quantity: 1, is_open_quantity: 0, is_open_price: 0, allow_send_to_kitchen: 0,
    allow_discount: 0, allow_change_price: 0, is_open_product: 1, allow_free: 0,
  }, "new product options backfill defaults without changing existing POS flags");
  await prepare("DELETE FROM products WHERE id='quantity-migration-product'").run();
  await prepare("DELETE FROM categories WHERE id='quantity-migration-category'").run();
  main = await prepare(
    "SELECT id FROM branches WHERE business_id='cafe' AND is_default=1",
  ).first("id");
  assert.ok(main, "an existing branch survives the additive POS migration");
  assert.ok(legacyToken, "the device migration fixture has a pre-existing session");
  const migrated = await prepare("SELECT disabled_control_pages_json FROM businesses WHERE id='cafe'").first("disabled_control_pages_json");
  assert.deepEqual(JSON.parse(migrated), ["catalog", "posProfiles", "sellingOverview", "posPaymentTypes"]);
  // These fixtures explicitly enable the sidebar pages for the POS API tests.
  const paymentMigration = await prepare("SELECT config_json,pending_config_json FROM pos_profiles WHERE id='payment-migration'").first();
  assert.deepEqual(JSON.parse(paymentMigration.config_json).payment_types, [
    { id: "legacy-cash", currency: "USD", allow_cash_float: true },
  ]);
  assert.deepEqual(JSON.parse(paymentMigration.pending_config_json).payment_types, [
    { id: "legacy-cash", currency: "KHR" },
  ]);
  const migratedConfig=JSON.parse(paymentMigration.config_json),pendingConfig=JSON.parse(paymentMigration.pending_config_json);
  assert.equal(migratedConfig.allow_close_working_day,true);
  assert.equal(migratedConfig.sale_document_number_on,"print_bill");
  assert.equal(pendingConfig.sale_series_id,migratedConfig.sale_series_id);
  const migratedSeries=await prepare("SELECT * FROM document_series WHERE id=?",migratedConfig.sale_series_id).first();
  assert.equal(migratedSeries.template,"OLD-INV-{YYYYMM}-");assert.equal(migratedSeries.current,256);
  assert.equal(await prepare("SELECT series_id FROM pos_document_ranges WHERE id='legacy-number-range'").first("series_id"),migratedSeries.id);
  assert.equal(await prepare("SELECT document_number FROM sales WHERE id='sale-type-migration'").first("document_number"),"OLD-INV-202611-000001");
  for(const [table,field] of [["working_days","working_day_series_id"],["cashier_shifts","cashier_shift_series_id"],["sales","sale_series_id"]]) {
    defaultSeriesConfig[field]=await prepare("SELECT id FROM document_series WHERE business_id='cafe' AND table_name=? ORDER BY id LIMIT 1",table).first("id");
  }
  assert.equal(JSON.parse(paymentMigration.config_json).default_sale_type,"dine_in");
  assert.equal(JSON.parse(paymentMigration.pending_config_json).default_sale_type,"dine_in");
  assert.equal(await prepare("SELECT sale_type FROM sales WHERE id='sale-type-migration'").first("sale_type"),"dine_in");
  await prepare("DELETE FROM pos_profiles WHERE id='payment-migration'").run();
  await prepare("UPDATE businesses SET disabled_control_pages_json='[]' WHERE id IN ('cafe','other')").run();
  assert.deepEqual((await read(legacyToken, "/profiles")).profiles, []);
  await account("username-manager", "cafe", "manager");
  await account("stranger", "other", "owner");
  await db.batch([
    prepare(
      "INSERT INTO table_groups(id,business_id,branch_id,name) VALUES ('patio','cafe',?,'Patio'),('other-patio','cafe','other-branch','Other patio')",
      main,
    ),
    prepare(
      `INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token)
      VALUES ('table-a','cafe',?,'patio','A','Table A','public-a'),
        ('table-b','cafe','other-branch','other-patio','B','Table B','public-b')`,
      main,
    ),
    prepare(`INSERT INTO categories(id,business_id,parent_id,name,slug) VALUES
      ('drinks','cafe',NULL,'Drinks','drinks'),('coffee-category','cafe','drinks','Coffee','coffee'),
      ('food','cafe',NULL,'Food','food'),('other-cat','other',NULL,'Other','other')`),
    prepare(
      `INSERT INTO products(id,business_id,category_id,name,slug,price_cents,modifier_groups_json)
      VALUES ('coffee','cafe','coffee-category','Coffee','coffee',2.51,?),
        ('food-product','cafe','food','Food','food',1,'[]'),
        ('other-product','other','other-cat','Other','other',1,'[]')`,
      JSON.stringify([
        {
          id: "discount",
          required: false,
          multiple: false,
          options: [{ id: "less", priceCents: -0.05 }],
        },
      ]),
    ),
    prepare(`INSERT INTO menus(id,business_id,parent_id,slug,name_en) VALUES
      ('main-menu','cafe',NULL,'main-menu','Menu'),('coffee-menu','cafe','main-menu','coffee-menu','Coffee'),
      ('food-menu','cafe',NULL,'food-menu','Food')`),
    prepare(`INSERT INTO menu_products (business_id,menu_id,product_id) VALUES
      ('cafe','coffee-menu','coffee'),('cafe','food-menu','food-product')`),
    prepare(
      `INSERT INTO products(id,business_id,category_id,name,slug,price_cents,portions_json)
      VALUES ('branch-only','cafe','coffee-category','Branch only','branch-only',3,?)`,
      JSON.stringify([
        {
          id: "branch-portion",
          label: "Single",
          priceCents: 3,
          branchId: "other-branch",
        },
      ]),
    ),
  ]);
  const email = emailFor("owner");
  admin = (
    await status(
      await request("/api/auth/login", null, "POST", {
        email,
        passwordProof: proofFor(email),
        authVersion: version,
      }),
      200,
    )
  ).token;
  discovery = await login("owner");
  cash = (
    await adminWrite("/payment-types", "POST", { name: "Cash", kind: "cash" })
  ).id;
  cashKHR = (await adminWrite("/payment-types", "POST", { name: "KHR drawer", kind: "cash", currency: "KHR" })).id;
  qr = (await adminWrite("/payment-types", "POST", { name: "QR", kind: "qr" }))
    .id;
});
after(async () => {
  if (runtime) await runtime.dispose();
});

test("public app release lookup reads only the matching platform from KV", async () => {
  const kv = await runtime.getKVNamespace("CATALOG_CACHE", "control");
  const key = "pos:app-release:v1:windows";
  const path = prefix + "/app-release";
  const metadata = {
    version: "1.10.0",
    build_number: 18,
    download_url: "https://downloads.example.test/ePOS.exe",
    published_on: "2026-12-05",
    release_notes: "Faster catalog navigation.",
  };
  assert.deepEqual(await read(null, "/app-release?platform=windows"), {
    platform: "windows", release: null,
  });
  await kv.put(key, JSON.stringify({ ...metadata, other_kv_fields: "ignored" }));
  const reply = await request(path + "?platform=windows", null);
  assert.match(reply.headers.get("cache-control"), /no-store/);
  assert.deepEqual(await status(reply, 200), { platform: "windows", release: metadata });
  assert.deepEqual(await read(null, "/app-release?platform=android"), {
    platform: "android", release: null,
  });
  await status(await request(path + "?platform=windows", null, "POST", {}), 405);
  await read(null, "/app-release", 400);
  await read(null, "/app-release?platform=linux", 400);
  for (const changed of [
    { version: "next" },
    { build_number: "18" },
    { download_url: "http://downloads.example.test/ePOS.exe" },
    { download_url: "https://user:secret@downloads.example.test/ePOS.exe" },
    { published_on: "2026-02-30" },
  ]) {
    await kv.put(key, JSON.stringify({ ...metadata, ...changed }));
    assert.equal((await read(null, "/app-release?platform=windows", 503)).code,
      "APP_RELEASE_UNAVAILABLE");
  }
  await kv.delete(key);
});

test("POS subscription limits apply across branches and use the paid sale date", async () => {
  const standard = await prepare(
    "SELECT pos_enabled,max_pos_profiles,max_daily_pos_sales FROM subscription_plans WHERE id='plan_standard'",
  ).first();
  assert.deepEqual(standard, { pos_enabled: 0, max_pos_profiles: null, max_daily_pos_sales: null });
  await db.batch([
    prepare(`INSERT INTO subscription_plans(id,code,name,pos_enabled,max_pos_profiles,max_daily_pos_sales)
      VALUES ('pos-test','pos-test','POS test',1,1,1)`),
    prepare("INSERT INTO business_subscriptions(id,business_id,plan_id) VALUES ('pos-test','cafe','pos-test')"),
  ]);

  try {
    const profile = await newProfile("Plan test");
    const profileInput = {
      name: "Plan test on second branch",
      branch_id: "other-branch",
      config: profileConfig(),
    };
    const limited = await adminWrite("/profiles", "POST", profileInput, 409);
    assert.equal(limited.code, "PLAN_POS_PROFILE_LIMIT");
    const inactive = await adminWrite("/profiles", "POST", { ...profileInput, is_active: false });
    const activate = () => adminWrite(`/profiles/${inactive.id}`, "PATCH", { is_active: true }, 409);
    assert.equal((await activate()).code, "PLAN_POS_PROFILE_LIMIT");
    await assert.rejects(
      prepare("UPDATE subscription_plans SET max_pos_profiles=0 WHERE id='pos-test'").run(),
      /PLAN_POS_PROFILE_IN_USE/,
    );

    const token = await start(profile);
    const first = await write(token, "/sales", { lines: [coffee()] });
    const next = await write(token, "/sales", { lines: [coffee()] });
    const checkout = (sale, expected, key) => write(
      token, `/sales/${sale.id}/checkout`, {
        revision: sale.revision,
        expected_total_minor: sale.total_minor,
        payments: [cashPayment(sale.total_minor)],
      }, expected, key,
    );
    const checkoutKey = randomUUID();
    const paid = await checkout(first, 200, checkoutKey);
    assert.deepEqual(await checkout(first, 200, checkoutKey), paid);
    assert.deepEqual(
      (await status(await request("/api/admin/workspace-access", admin), 200)).accessibleControlPages,
      ["users", "sellingOverview", "cashierShiftOverview", "posProfiles", "documentSeries", "revenueGroups", "deliveryCompanies", "posSaleTypes", "posPaymentTypes", "currencyExchange", "printers", "posCustomers", "salesList", "pendingSales", "tablePlan", "workingDays", "cashierShifts", "saleSummaryReport", "saleTransactionReport", "hourlySaleSummary", "topSaleReport", "paymentTypeBreakdown", "voidSaleReport", "saleAnalyticsReport"],
    );
    const choices = await adminWrite("/profile-options", "GET", undefined, 200);
    assert.ok(choices.branches.some((branch) => branch.id === main));
    assert.ok(choices.table_groups.some((group) => group.id === "patio" && group.branch_id === main));
    assert.ok(choices.categories.some((category) => category.id === "coffee-category" && category.parent_id === "drinks"));
    assert.ok(choices.menus.some((menu) => menu.id === "coffee-menu" && menu.parent_id === "main-menu"));
    assert.ok(choices.payment_types.some((payment) => payment.id === cash));
    const overview = await adminWrite("/overview", "GET", undefined, 200);
    assert.equal(overview.business_date, paid.business_date);
    assert.deepEqual(overview.currencies, [{
      currency: "USD", completed_count: 1, open_count: 1, net_minor: paid.total_minor,
    }]);
    const sales = await adminWrite(`/sales?status=paid&business_date=${paid.business_date}`, "GET", undefined, 200);
    assert.deepEqual(sales.sales.map(({ id, profile_name }) => [id, profile_name]), [[paid.id, profile.name]]);
    await adminWrite("/sales?business_date=2026-02-30", "GET", undefined, 400);
    assert.equal((await checkout(next, 409)).code, "PLAN_DAILY_POS_SALE_LIMIT");
    assert.equal((await read(token, `/sales/${next.id}`)).status, "open");
    const reversed = await write(token, `/sales/${first.id}/reverse`, { reason: "Return" });
    assert.equal(reversed.reverses_sale_id, first.id);
    assert.equal((await adminWrite("/overview", "GET", undefined, 200)).currencies[0].net_minor, 0);
    assert.equal((await checkout(next, 409)).code, "PLAN_DAILY_POS_SALE_LIMIT");

    await prepare("UPDATE sales SET business_date=date(business_date,'-1 day') WHERE id=?", first.id).run();
    assert.equal((await checkout(next, 200)).business_date, paid.business_date);
    await adminWrite(`/profiles/${profile.id}`, "PATCH", { is_active: false }, 200);
    await adminWrite(`/profiles/${inactive.id}`, "PATCH", { is_active: true }, 200);
    const otherBranchToken = await start(inactive);
    assert.equal((await read(otherBranchToken, "/context")).profile.branch_id, "other-branch");

    await prepare("UPDATE subscription_plans SET pos_enabled=0 WHERE id='pos-test'").run();
    assert.equal((await read(otherBranchToken, "/context", 403)).code, "PLAN_POS_DISABLED");
    assert.equal((await adminWrite("/profiles", "GET", undefined, 403)).code, "PLAN_POS_DISABLED");
    assert.deepEqual((await status(await request("/api/admin/workspace-access", admin), 200)).accessibleControlPages, ["users"]);
    assert.equal((await adminWrite("/sales", "GET", undefined, 403)).code, "PLAN_POS_DISABLED");
    const loginResult = await status(await request(prefix + "/auth/login", null, "POST", {
      business_slug: "cafe", email: emailFor("owner"), password_proof: proofFor(emailFor("owner")),
      auth_version: version,
    }), 403);
    assert.equal(loginResult.code, "PLAN_POS_DISABLED");
    assert.ok(await login("stranger", "other"));
  } finally {
    await db.batch([
      prepare("DELETE FROM pos_profiles WHERE business_id='cafe'"),
      prepare("DELETE FROM business_subscriptions WHERE id='pos-test'"),
      prepare("DELETE FROM subscription_plans WHERE id='pos-test'"),
    ]);
  }
});

test("Control POS profile allowance stays live across branches, plan edits and concurrent creation", async () => {
  await db.batch([
    prepare(`INSERT INTO subscription_plans(id,code,name,pos_enabled,max_pos_profiles)
      VALUES ('profile-quota-test','profile-quota-test','Profile quota',1,1)`),
    prepare("INSERT INTO business_subscriptions(id,business_id,plan_id) VALUES ('profile-quota-test','cafe','profile-quota-test')"),
  ]);
  let otherProfile;
  let otherPayment;
  const otherEmail = emailFor("stranger");
  const otherAdmin = (await status(await request("/api/auth/login", null, "POST", {
    email: otherEmail,passwordProof: proofFor(otherEmail),authVersion: version,
  }),200)).token;
  const quota = () => adminWrite("/profile-quota","GET",undefined,200);
  try {
    assert.deepEqual(await quota(),{ active: 0,limit: 1 });
    const active = await newProfile("Quota first",{});
    const inactive = await adminWrite("/profiles","POST",{
      name: "Quota inactive",branch_id: "other-branch",is_active: false,config: profileConfig(),
    });
    const page = await adminWrite("/profiles?page_size=1","GET",undefined,200);
    assert.equal(page.profiles.length,1);
    assert.equal(page.has_more,true);
    assert.deepEqual(page.profile_quota,{ active: 1,limit: 1 });
    await adminWrite("/profiles/" + active.id,"PATCH",{ name: "Rename at capacity" },200);
    assert.deepEqual(await quota(),{ active: 1,limit: 1 });

    otherPayment = await adminWrite("/payment-types","POST",{ name: "Quota other cash",kind: "cash" },201,otherAdmin);
    const otherBranch = await prepare("SELECT id FROM branches WHERE business_id='other' AND is_default=1").first("id");
    otherProfile = await adminWrite("/profiles","POST",{
      name: "Other business quota",branch_id: otherBranch,
      config: { sale_series_id:await prepare("SELECT id FROM document_series WHERE business_id='other' AND table_name='sales' LIMIT 1").first("id"),payment_types: [{ id: otherPayment.id,currency: "USD" }],default_payment_type_id: otherPayment.id },
    },201,otherAdmin);
    assert.deepEqual(await adminWrite("/profile-quota","GET",undefined,200,otherAdmin),{ active: 1,limit: null });
    assert.deepEqual(await quota(),{ active: 1,limit: 1 });
    await adminWrite("/profiles/" + active.id,"PATCH",{ is_active: false },200);
    assert.deepEqual(await quota(),{ active: 0,limit: 1 });
    const attempts = await Promise.all([main,"other-branch"].map(async (branch,index) => {
      const response = await request(setup + "/profiles",admin,"POST",{
        name: "Racing profile " + index,branch_id: branch,config: profileConfig(),
      });
      return { status: response.status,data: await response.json() };
    }));
    assert.deepEqual(attempts.map(attempt => attempt.status).sort(),[201,409]);
    assert.equal(attempts.find(attempt => attempt.status === 409).data.code,"PLAN_POS_PROFILE_LIMIT");
    assert.deepEqual(await quota(),{ active: 1,limit: 1 });
    assert.equal((await adminWrite("/profiles/" + inactive.id,"PATCH",{ is_active: true },409)).code,"PLAN_POS_PROFILE_LIMIT");

    await prepare("UPDATE subscription_plans SET max_pos_profiles=2 WHERE id='profile-quota-test'").run();
    assert.deepEqual(await quota(),{ active: 1,limit: 2 });
    await adminWrite("/profiles/" + inactive.id,"PATCH",{ is_active: true },200);
    assert.deepEqual(await quota(),{ active: 2,limit: 2 });
    await prepare("UPDATE subscription_plans SET max_pos_profiles=NULL WHERE id='profile-quota-test'").run();
    assert.deepEqual(await quota(),{ active: 2,limit: null });
    await newProfile("Unlimited profile",{});
    const all = await adminWrite("/profiles","GET",undefined,200);
    assert.deepEqual(all.profile_quota,{ active: 3,limit: null });
    for (const profile of all.profiles.filter(profile => profile.is_active))
      await adminWrite("/profiles/" + profile.id,"PATCH",{ is_active: false },200);
    await prepare("UPDATE subscription_plans SET max_pos_profiles=0 WHERE id='profile-quota-test'").run();
    assert.deepEqual(await quota(),{ active: 0,limit: 0 });
    assert.equal((await adminWrite("/profiles","POST",{ name: "Zero allowance",branch_id: main,config: profileConfig() },409)).code,"PLAN_POS_PROFILE_LIMIT");
    await adminWrite("/profiles","POST",{ name: "Inactive draft",branch_id: main,is_active: false,config: profileConfig() });
    assert.deepEqual(await quota(),{ active: 0,limit: 0 });
    assert.deepEqual(await adminWrite("/profile-quota","GET",undefined,200,otherAdmin),{ active: 1,limit: null });
    await status(await request(setup + "/profile-quota",null),401);
  } finally {
    await db.batch([
      prepare("DELETE FROM pos_profiles WHERE business_id='cafe'"),
      ...(otherProfile ? [prepare("DELETE FROM pos_profiles WHERE id=? AND business_id='other'",otherProfile.id)] : []),
      ...(otherPayment ? [prepare("DELETE FROM pos_payment_types WHERE id=? AND business_id='other'",otherPayment.id)] : []),
      prepare("DELETE FROM business_subscriptions WHERE id='profile-quota-test'"),
      prepare("DELETE FROM subscription_plans WHERE id='profile-quota-test'"),
    ]);
  }
});

test("operators edit their own display name independently or with their username", async () => {
  const id = "profile-names-cashier";
  await account(id, "cafe", "editor");
  const profile = await newProfile("Profile names", {});
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: [id] }, 200);
  const token = await start(profile, await login(id));
  const save = (body, expected = 200, key = randomUUID()) =>
    write(token, "/operator/profile", body, expected, key, "PUT");
  const both = {display_name: "  ???  ", username: "front.names"};
  const key = randomUUID();
  const result = await save(both, 200, key);
  assert.deepEqual(result, {user_id: id, username: "front.names", display_name: "???"});
  assert.deepEqual(await save(both, 200, key), result);
  await save({display_name: " ", username: null}, 400);
  assert.deepEqual(await read(token, "/operator/username"), result);
  const renamed = await save({display_name: "Counter staff"});
  assert.equal(renamed.username, "front.names");
  assert.equal((await read(token, "/context")).operator.name, "Counter staff");
  const owner = await start(profile);
  await write(owner, "/operator/username", {username: "taken.profile.name"}, 200, randomUUID(), "PUT");
  await save({display_name: "Should roll back", username: "taken.profile.name"}, 409);
  assert.deepEqual(await read(token, "/operator/username"), renamed);
  await write(owner, "/operator/username", {username: null}, 200, randomUUID(), "PUT");
});

test("staff usernames use the existing password proof and respect business and profile access", async () => {
  await account("username-ungranted", "cafe", "editor");
  const profile = await newProfile("Staff usernames", {});
  const otherProfile = await newProfile("No cashier grant", {}, "other-branch");
  const owner = await start(profile);
  const other = await start(otherProfile);
  const manager = await start(profile, await login("username-manager"));
  const resolveUsername = (token, username) => request(prefix + "/auth/resolve-username", token, "POST", { username });
  const assign = (token, id, username, expected = 200, key = randomUUID()) =>
    write(token, `/staff/${id}/username`, { username }, expected, key, "PUT");
  const usernameLogin = (username, slug = "cafe", proof = proofFor(emailFor("cashier"))) =>
    request(prefix + "/auth/login", null, "POST", {
      business_slug: slug, email: emailFor("cashier"), username,
      password_proof: proof, auth_version: version,
    }, undefined, { "cf-connecting-ip": "198.51.100.10" });

  await status(await resolveUsername(null, "front.till"), 401);
  await status(await resolveUsername(discovery, "front.till"), 403);
  assert.equal((await read(owner, "/staff?page_size=1")).staff[0].user_id, "username-manager");
  await assign(owner, "cashier", "front.till", 404);
  await assign(owner, "stranger", "front.till", 404);
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: ["cashier"] }, 200);

  const command = randomUUID();
  assert.deepEqual(await assign(manager, "cashier", "Front.Till", 200, command), {
    user_id: "cashier", username: "front.till",
  });
  await assign(manager, "cashier", "Front.Till", 200, command);
  assert.equal((await assign(manager, "cashier", "changed", 409, command)).code, "IDEMPOTENCY_CONFLICT");
  assert.equal((await assign(owner, "username-manager", "front.till", 409)).code, "POS_USERNAME_TAKEN");
  await assign(owner, "username-manager", "@invalid", 400);
  const { staff } = await read(owner, "/staff?page_size=1");
  assert.deepEqual(staff, [{ user_id: "cashier", name: "cashier", role: "editor", username: "front.till" }]);
  assert.deepEqual((await read(owner, "/staff")).staff.map(row => row.user_id), ["cashier", "username-manager"]);

  const resolved = await resolveUsername(owner, " FRONT.TILL ");
  assert.equal(resolved.headers.get("cache-control"), "private, no-store");
  assert.deepEqual(await status(resolved, 200), { email: emailFor("cashier") });
  await status(await resolveUsername(other, "front.till"), 404);
  await status(await usernameLogin("front.till", "other"), 401);
  await status(await usernameLogin("front.till", "cafe", "0".repeat(64)), 401);
  const loginResult = await status(await usernameLogin("Front.Till"), 200);
  assert.equal(loginResult.user_id, "cashier");
  const cashier = await start(profile, loginResult.token);
  await status(await resolveUsername(cashier, "front.till"), 403);
  assert.deepEqual((await read(cashier, "/staff")).staff, [
    { user_id: "cashier", name: "cashier", role: "editor", username: "front.till" },
  ]);
  await assign(cashier, "username-manager", "self-set", 403);
  await assign(cashier, "cashier", "SELF-SET");
  assert.equal((await read(cashier, "/staff")).staff[0].username, "self-set");
  await assign(cashier, "cashier", null);
  assert.equal((await read(cashier, "/staff")).staff[0].username, null);

  const competing = await Promise.all(["cashier", "username-manager"].map((id) =>
    request(prefix + `/staff/${id}/username`, owner, "PUT", { username: "same-till" }, randomUUID()),
  ));
  assert.deepEqual(competing.map((response) => response.status).sort(), [200, 409]);
  await status(competing.find((response) => response.status === 409), 409);
  await assign(owner, "cashier", null);
  await status(await resolveUsername(owner, "front.till"), 404);
  await status(await usernameLogin("front.till"), 401);
  assert.equal((await read(cashier, "/context")).operator.id, "cashier");
  await assign(owner, "cashier", "front.till");
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: [] }, 200);
  await status(await resolveUsername(owner, "front.till"), 404);
  await read(cashier, "/context", 403);
});

test("profile selection, CORS, branch and tenant boundaries, and live access revocation", async () => {
  const profile = await newProfile("Patio", { selected_ids: ["drinks"] });
  const another = await newProfile("Other branch", {}, "other-branch");
  assert.equal(
    (await read(discovery, "/context", 403)).code,
    "PROFILE_REQUIRED",
  );
  await read(admin, "/profiles", 401);
  const token = await start(profile);
  assert.deepEqual((await read(token, "/context")).business.currency_precision, { USD: 2, KHR: 0 });
  await status(await request(setup + "/profiles", token), 401);
  assert.equal((await read(token, "/tables")).tables[0].id, "table-a");
  assert.deepEqual(
    (await read(token, "/catalog")).products.map((row) => row.id),
    ["coffee"],
  );
  await write(token, "/sales", { table_id: "table-b", lines: [coffee()] }, 404);
  await write(
    token,
    "/sales",
    { lines: [{ product_id: "other-product", quantity: 1 }] },
    409,
  );
  const otherBranch = await start(another);
  assert.deepEqual(
    (await read(otherBranch, "/tables")).tables.map((row) => row.id),
    ["table-b"],
  );
  assert.ok(
    (await read(otherBranch, "/catalog")).products.some(
      (row) => row.id === "branch-only",
    ),
  );
  await write(
    token,
    "/sales",
    {
      lines: [
        {
          product_id: "branch-only",
          quantity: 1,
          portion_id: "branch-portion",
        },
      ],
    },
    409,
  );

  const cashier = await login("cashier");
  assert.deepEqual((await read(cashier, "/profiles")).profiles, []);
  await status(
    await request(prefix + "/sessions", cashier, "POST", {
      profile_id: profile.id,
    }),
    404,
  );
  await adminWrite(
    `/profiles/${profile.id}/grants`,
    "PUT",
    { user_ids: ["stranger"] },
    400,
  );
  await adminWrite(
    `/profiles/${profile.id}/grants`,
    "PUT",
    { user_ids: ["cashier"] },
    200,
  );
  assert.deepEqual(
    (await read(cashier, "/profiles")).profiles.map((row) => row.id),
    [profile.id],
  );
  const cashierToken = await start(profile, cashier);
  await write(cashierToken, "/working-days", {}, 403);
  await adminWrite(
    `/profiles/${profile.id}/grants`,
    "PUT",
    { user_ids: [] },
    200,
  );
  assert.equal(
    (await read(cashierToken, "/context", 403)).code,
    "PROFILE_ACCESS_REVOKED",
  );
  const foreign = await login("stranger", "other");
  await status(
    await request(prefix + "/sessions", foreign, "POST", {
      profile_id: profile.id,
    }),
    404,
  );
  const preflight = await request(
    prefix + "/sales",
    null,
    "OPTIONS",
    undefined,
    undefined,
    { origin: "https://pos.test" },
  );
  assert.equal(
    preflight.headers.get("access-control-allow-origin"),
    "https://pos.test",
  );
  assert.match(
    preflight.headers.get("access-control-allow-headers"),
    /idempotency-key/,
  );
  const adminPreflight = await request(
    setup + "/profiles",
    null,
    "OPTIONS",
    undefined,
    undefined,
    { origin: "https://pos.test" },
  );
  assert.equal(adminPreflight.headers.get("access-control-allow-origin"), null);
  await status(
    await request(prefix + "/sessions/current", token, "DELETE"),
    200,
  );
  await read(token, "/context", 401);
});

test("hosted carryover bills can be edited and settled in the next shift", async () => {
  const profile = await newProfile("Hosted carryover", {
    working_day_enabled: true, cashier_shift_enabled: true,
  });
  const token = await start(profile);
  const day = await write(token, "/working-days", {});
  const first = await write(token, "/cashier-shifts", {});
  const bills = [];
  for (const state of ["open", "submitted", "bill_requested"]) {
    let bill = await write(token, "/sales", { lines: [coffee()] });
    if (state !== "open") bill = await write(token, `/sales/${bill.id}/submit`, {}, 200);
    if (state === "bill_requested") bill = await write(token, `/sales/${bill.id}/request-bill`, { revision: bill.revision }, 200);
    bills.push(bill);
  }
  await closeShift(token, first, await reconciliation(token, first));
  const current = await write(token, "/cashier-shifts", {});
  const expected = { working_day_id: day.id, shift_id: current.id, business_date: day.business_date };
  for (let bill of bills) {
    const originalStatus = bill.status;
    const originalCreated = bill.created_at;
    const originalLine = bill.lines[0];
    const staleContext = { ...expected, shift_id: first.id };
    const checkout = {
      revision: bill.revision, expected_total_minor: bill.total_minor,
      expected_context: staleContext, payments: [cashPayment(bill.total_minor)],
    };
    assert.equal((await write(token, `/sales/${bill.id}/checkout`, checkout, 409)).code, "SALE_CONTEXT_CHANGED");
    if (originalStatus === "submitted") {
      const append = { revision: bill.revision, expected_context: staleContext, lines: [coffee()] };
      assert.equal((await write(token, `/sales/${bill.id}/append-items`, append, 409)).code, "SALE_CONTEXT_CHANGED");
      bill = await write(token, `/sales/${bill.id}/append-items`, { ...append, expected_context: expected }, 200);
      assert.equal(bill.lines.length, 2);
      bill = await write(token, `/sales/${bill.id}/edit-items`, {
        revision: bill.revision, expected_context: expected, lines: [],
        voided_items: [{ line_key: bill.lines[1].line_key, reason: "Remove extra coffee" }],
      }, 200);
      assert.equal(bill.lines.length, 1);
    }
    // Exercise the full-cart hosted submit used by POS before checkout.
    if (originalStatus !== "bill_requested") {
      bill = await write(token, `/sales/${bill.id}/submit`, {
        hosted_revision: bill.revision, expected_total_minor: bill.total_minor,
        expected_context: expected, lines: bill.lines.map(line => ({
          ...coffee(line.quantity), line_key: line.line_key, price_list_id: line.price_list_id,
        })),
      }, 200);
    }
    const paid = await write(token, `/sales/${bill.id}/checkout`, {
      revision: bill.revision, expected_total_minor: bill.total_minor,
      expected_context: expected, payments: [cashPayment(bill.total_minor)],
    }, 200);
    assert.equal(paid.shift_id, current.id);
    assert.equal(paid.receipt.opening_shift_id, first.id);
    assert.equal(paid.created_at, originalCreated);
    assert.equal(paid.total_minor, bills[0].total_minor);
    assert.equal(paid.lines[0].line_key, originalLine.line_key);
    const listed = (await read(token, "/sales?history=active")).sales.find(row => row.id === paid.id);
    assert.equal(listed.shift_number, current.document_number);
    await write(token, `/sales/${bill.id}/checkout`, {
      revision: paid.revision, expected_total_minor: paid.total_minor,
      expected_context: expected, payments: [cashPayment(paid.total_minor)],
    }, 409);
  }
  await closeShift(token, current, await reconciliation(token, current));
  await write(token, `/working-days/${day.id}/close`, {}, 200);
});

test("two profiles share an overnight day, carry bills between shifts and reconcile split tenders and reversals", async () => {
  const config = {
    working_day_enabled: true,
    cashier_shift_enabled: true,
    tax_mode: "exclusive",
    tax_rate_bps: 1000,
  };
  const a = await newProfile("Register A", config);
  const b = await newProfile("Register B", config);
  const token = await start(a);
  const second = await start(b);
  const customer = await adminWrite("/customers", "POST", {
    name: "Customer A",
    external_reference: "crm-001",
  });
  assert.ok(
    (await read(token, "/customers")).customers.some(
      (row) => row.id === customer.id,
    ),
  );
  const day = await write(token, "/working-days", {});
  assert.equal(day.business_date, (await read(token, "/context")).local_date);
  assert.equal((await read(second, "/context")).working_day.id, day.id);
  await write(second, "/working-days", {}, 409);
  // Make the open day span midnight without changing the runtime clock or token expiry.
  const prior = new Date(
    Date.parse(day.business_date + "T00:00:00Z") - 86_400_000,
  )
    .toISOString()
    .slice(0, 10);
  await prepare(
    "UPDATE working_days SET business_date=?,opened_at=? WHERE id=?",
    prior,
    prior + "T16:59:00.000Z",
    day.id,
  ).run();

  const initial = await write(token, "/cashier-shifts", {});
  const otherShift = await write(second, "/cashier-shifts", {});
  const sale = await write(token, "/sales", {
    table_id: "table-a",
    customer_id: customer.id,
    lines: [coffee(2)],
  });
  const parallelBill = await write(second, "/sales", {
    table_id: "table-a",
    lines: [coffee()],
  });
  assert.equal(sale.total_minor, 552);
  assert.equal(sale.tax_minor, 50);
  assert.ok(!Object.hasOwn(sale.receipt, "copies"));
  assert.equal(sale.lines[0].product_id, "coffee");
  assert.equal(sale.business_date, prior);
  assert.equal(sale.customer_name, "Customer A");
  await read(second, `/sales/${sale.id}`, 404);
  assert.equal((await read(token, "/tables")).tables[0].open_sale_id, sale.id);
  assert.equal(
    (
      await write(
        token,
        "/sales",
        { table_id: "table-a", lines: [coffee()] },
        409,
      )
    ).code,
    "TABLE_OCCUPIED",
  );

  const queued = await adminWrite(
    `/profiles/${a.id}`,
    "PATCH",
    { config: profileConfig({ ...config, show_cash_float_closing_amount: false }) },
    200,
  );
  assert.equal(queued.config.show_cash_float_closing_amount, true);
  assert.equal(queued.pending_config.show_cash_float_closing_amount, false);
  await closeShift(token, initial, await reconciliation(token, initial));
  await write(
    token,
    `/sales/${sale.id}/checkout`,
    { revision: 1, expected_total_minor: 552, payments: [] },
    409,
  );
  await write(
    second,
    `/sales/${parallelBill.id}/cancel`,
    { revision: 1, reason: "Guest cancelled" },
    200,
  );
  await closeShift(
    second,
    otherShift,
    await reconciliation(second, otherShift),
  );
  assert.equal(
    (await write(token, `/working-days/${day.id}/close`, {}, 409)).code,
    "WORKING_DAY_HAS_ACTIVITY",
  );

  const shift = await write(token, "/cashier-shifts", {
    opening_cash: [cashPayment(1000), cashPayment(10_000, "KHR")],
  });
  const stale = await reconciliation(token, shift);
  await write(token, `/cashier-shifts/${shift.id}/cash-floats`, {
    ...cashPayment(250),
    kind: "cash_in",
    reason: "Drawer top-up",
  });
  await write(token, `/cashier-shifts/${shift.id}/cash-floats`, {
    ...cashPayment(125),
    kind: "cash_out",
    reason: "Safe drop",
  });
  assert.equal(
    (await closeShift(token, shift, stale, 409)).code,
    "RECONCILIATION_CHANGED",
  );
  const tender = [
    cashPayment(200),
    cashPayment(75, "USD", { entry_type: "change" }),
    {
      payment_type_id: qr,
      currency: "USD",
      amount_minor: 100,
      reference: "QR-REFERENCE",
    },
    cashPayment(13_080, "KHR"),
  ];
  const checkout = { revision: 1, expected_total_minor: 552, payments: tender };
  await write(
    token,
    `/sales/${sale.id}/checkout`,
    {
      ...checkout,
      payments: [
        cashPayment(552),
        cashPayment(1, "KHR", { entry_type: "change" }),
      ],
    },
    400,
  );
  const key = randomUUID();
  const paid = await write(
    token,
    `/sales/${sale.id}/checkout`,
    checkout,
    200,
    key,
  );
  assert.equal(paid.business_date, prior);
  assert.equal(paid.shift_id, shift.id);
  assert.equal(paid.payments[1].amount_minor, -75);
  assert.deepEqual(
    await write(token, `/sales/${sale.id}/checkout`, checkout, 200, key),
    paid,
  );
  assert.equal(
    (
      await write(
        token,
        `/sales/${sale.id}/checkout`,
        { ...checkout, expected_total_minor: 551 },
        409,
        key,
      )
    ).code,
    "IDEMPOTENCY_CONFLICT",
  );
  assert.equal(
    (await read(token, "/sales?business_date=" + prior)).sales[0].id,
    sale.id,
  );
  assert.equal(
    (await read(token, `/cashier-shifts/${shift.id}/cash-floats`)).cash_floats
      .length,
    4,
  );
  const preview = await reconciliation(token, shift);
  assert.deepEqual(
    Object.fromEntries(
      preview.counts.map((row) => [
        row.payment_type_id + row.currency,
        row.expected_minor,
      ]),
    ),
    { [cash + "USD"]: 1250, [cashKHR + "KHR"]: 23080, [qr + "USD"]: 100 },
  );

  const reversal = await write(token, `/sales/${sale.id}/reverse`, {
    reason: "Full refund processed at register",
  });
  assert.equal(reversal.reverses_sale_id, sale.id);
  assert.equal(reversal.total_minor, -552);
  assert.deepEqual(
    reversal.payments.map((entry) => entry.amount_minor),
    [-200, 75, -100, -13080],
  );
  await write(token, `/sales/${sale.id}/reverse`, { reason: "Duplicate" }, 409);
  assert.equal(
    (await read(token, `/sales/${sale.id}`)).reversed_by_sale_id,
    reversal.id,
  );
  assert.equal((await read(token, `/sales/${sale.id}`)).payments.length, 4);
  const closed = await closeShift(
    token,
    shift,
    await reconciliation(token, shift),
  );
  assert.ok(closed.closing_counts.every((row) => row.variance_minor === 0));
  assert.deepEqual(await read(token, `/cashier-shifts/${shift.id}`), closed);
  const activeProfile = await adminWrite("/profiles/" + a.id, "GET", undefined, 200);
  assert.equal(activeProfile.config.show_cash_float_closing_amount, false);
  await write(token, `/working-days/${day.id}/close`, {}, 200);
});

test("receipt design management endpoints are removed without deleting saved designs", async () => {
  const profile = await newProfile("Retired receipt management", {});
  const designs = [{ id: "existing-receipt", name: "Saved receipt", type: "pos_receipt", yaml: "existing source" }];
  await prepare("INSERT INTO pos_receipt_designs(profile_id,revision,templates_json) VALUES (?,1,?)",
    profile.id,JSON.stringify(designs)).run();
  const path = setup + "/profiles/" + profile.id + "/receipt-designs";
  for (const method of ["GET","PUT","POST","DELETE"]) {
    await status(await request(path,admin,method,method === "PUT" ? {revision:1,templates:[]} : undefined),404);
  }
  await status(await request(path,null),401);
  assert.deepEqual(JSON.parse(await prepare("SELECT templates_json FROM pos_receipt_designs WHERE profile_id=?",profile.id)
    .first("templates_json")),designs);
});

test("profile APIs omit retired receipt settings from new, existing and pending configurations", async () => {
  const retired = {
    receipt_template: { title: "Old receipt", footer: "Old footer", show_tax: true },
    print_copies: 3,
    receipt_templates: [{id:"old",name:"Old receipt"}],
    default_receipt_templates: {receipt:"old",kitchen_receipt:null,qr_label:null},
    receipt_designs: {version:1,revision:1,templates:[]},
    assets: {print_logo_url:"https://media.test/old-logo"},
  };
  const assertRemoved = config => {
    for (const key of Object.keys(retired)) assert.ok(!Object.hasOwn(config,key),key);
  };
  const profile = await newProfile("Receipt-free profile",retired);
  assertRemoved(profile.config);
  assertRemoved(JSON.parse(await prepare("SELECT config_json FROM pos_profiles WHERE id=?",profile.id).first("config_json")));
  const token = await start(profile);
  const bill = await write(token,"/sales",{lines:[coffee()]});
  assert.ok(!Object.hasOwn(bill.receipt,"template"));
  assert.ok(!Object.hasOwn(bill.receipt,"copies"));
  assert.equal(bill.receipt.profile_name,profile.name);

  // Simulate stored profiles and a receipt snapshot created before the feature was removed.
  const oldConfig = {...profile.config,...retired};
  const historicReceipt = {...bill.receipt,template:retired.receipt_template,copies:3};
  await db.batch([
    prepare("UPDATE pos_profiles SET config_json=?,pending_config_json=? WHERE id=?",
      JSON.stringify(oldConfig),JSON.stringify({...oldConfig,prompt_guest_cover:true}),profile.id),
    prepare("UPDATE sales SET receipt_json=? WHERE id=?",JSON.stringify(historicReceipt),bill.id),
  ]);
  const existing = await adminWrite("/profiles/"+profile.id,"GET",undefined,200);
  assertRemoved(existing.config);
  assertRemoved(existing.pending_config);
  const list = await adminWrite("/profiles?page_size=100","GET",undefined,200);
  assertRemoved(list.profiles.find(row=>row.id===profile.id).config);
  const discovered = await read(discovery,"/profiles?page_size=100");
  assertRemoved(discovered.profiles.find(row=>row.id===profile.id).config);
  assertRemoved((await read(token,"/context")).profile.config);
  assert.deepEqual((await read(token,"/sales/"+bill.id)).receipt,historicReceipt);

  const queued = await adminWrite("/profiles/"+profile.id,"PATCH",{
    config:profileConfig({...oldConfig,prompt_guest_cover:true}),
  },200);
  assertRemoved(queued.config);
  assertRemoved(queued.pending_config);
  assert.equal(queued.pending_config.prompt_guest_cover,true);
  assertRemoved(JSON.parse(await prepare("SELECT pending_config_json FROM pos_profiles WHERE id=?",profile.id).first("pending_config_json")));
  await write(token,"/sales/"+bill.id+"/cancel",{revision:bill.revision,reason:"Test"},200);
  assertRemoved((await read(token,"/context")).profile.config);
  assert.deepEqual((await read(token,"/sales/"+bill.id)).receipt,historicReceipt);
});

test("POS category management uses catalog permissions, revisions and safe deletion", async () => {
  const profile = await newProfile("Manage categories", {catalog_mode: "category"});
  const manager = await start(profile, await login("username-manager"));
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", {user_ids: ["cashier"]}, 200);
  const cashier = await start(profile, await login("cashier"));
  const path = "/manage/categories";
  const management = path + "?management=1";
  const draft = {name_km: "Bakery", name_en: "Bakery", parent_id: null, sort_order: 0, is_active: true};
  const find = async id => (await read(manager, management)).categories.find(row => row.id === id);
  await read(cashier, management, 403);
  await write(cashier, path, draft, 403);
  await write(manager, path, {...draft, parent_id: "other-cat"}, 400);
  const key = randomUUID();
  const {id} = await write(manager, path, draft, 201, key);
  assert.equal((await write(manager, path, draft, 201, key)).id, id);
  const {id: child} = await write(manager, path, {...draft, name_km: "Bread", parent_id: id});
  const current = await find(id);
  assert.equal(current.name_km, "Bakery");
  await write(manager, path + "/" + id, {...draft, parent_id: child, revision: current.revision}, 400, randomUUID(), "PATCH");
  assert.equal((await write(manager, path + "/" + id, {revision: current.revision}, 409, randomUUID(), "DELETE")).code, "CATEGORY_IN_USE");
  await write(manager, path + "/" + id, {...draft, is_active: false, revision: current.revision}, 200, randomUUID(), "PATCH");
  assert.equal((await find(id)).is_active, 0);
  assert.ok(!(await read(manager, path)).categories.some(row => row.id === id));
  assert.equal((await write(manager, path + "/" + id, {...draft, revision: current.revision}, 409, randomUUID(), "PATCH")).code, "CATEGORY_CHANGED");
  const drinks = await find("coffee-category");
  assert.equal((await write(manager, path + "/coffee-category", {revision: drinks.revision}, 409, randomUUID(), "DELETE")).code, "CATEGORY_IN_USE");
  await write(manager, path + "/" + child, {revision: (await find(child)).revision}, 200, randomUUID(), "DELETE");
  await write(manager, path + "/" + id, {revision: (await find(id)).revision}, 200, randomUUID(), "DELETE");
  assert.equal(await find(id), undefined);
});

test("POS product management grants owners and managers catalog access and creates a photographed product once", async () => {
  const profile = await newProfile("Manage products", {catalog_mode: "category"});
  const owner = await start(profile);
  const manager = await start(profile, await login("username-manager"));
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", {user_ids: ["cashier"]}, 200);
  const cashier = await start(profile, await login("cashier"));
  const path = "/manage/products";
  await read(cashier, path, 403);
  await read(cashier, "/manage/categories", 403);
  await write(cashier, path, {}, 403);
  await status(await request(prefix + path + "/photo", cashier, "POST"), 403);
  const { categories, menus_enabled, menus } = await read(manager, "/manage/categories");
  assert.equal(menus_enabled, true);
  assert.ok(menus.some(row => row.id === "coffee-menu" && row.parent_id === "main-menu"));
  assert.ok(categories.some(row => row.id === "drinks"));
  assert.equal(categories.find(row => row.id === "coffee-category").parent_id, "drinks");
  assert.ok(!categories.some(row => row.id === "other-cat"));
  const first = await read(manager, path + "?page_size=1");
  assert.equal(first.products.length, 1);
  assert.equal(first.has_more, true);

  await prepare(`INSERT INTO price_lists(id,business_id,name,is_normal)
    SELECT 'manage-test-normal','cafe','Normal Rate',1 WHERE NOT EXISTS
    (SELECT 1 FROM price_lists WHERE business_id='cafe' AND is_normal=1)`).run();
  let product;
  try {
    const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aL1sAAAAASUVORK5CYII=", "base64");
    const form = new FormData();
    form.set("file", new Blob([png], {type: "image/png"}), "product.png");
    const image = new Request("http://localhost" + prefix + path + "/photo", {method: "POST", body: form});
    const media = await status(await runtime.dispatchFetch(image.url, {method: "POST",
      headers: {authorization: "Bearer " + manager, "content-type": image.headers.get("content-type")},
      body: await image.arrayBuffer()}), 201);
    const body = {code: "MNG01", name: "Test tea", name_en: "Green tea", name_zh: "綠茶",
      price_minor: 375, currency: "USD", category_id: "drinks", media_id: media.id, menu_ids: ["coffee-menu"]};
    const key = randomUUID();
    await write(manager, path, {...body, category_id: "other-cat"}, 404);
    await write(owner, path, {...body, price_minor: -1}, 400);
    await write(owner, path, {...body, menu_ids: ["main-menu"]}, 400);
    await write(owner, path, {...body, menu_ids: ["missing-menu"]}, 400);
    await write(owner, path, {...body, name_en: 42}, 400);
    product = await write(manager, path, body, 201, key);
    assert.deepEqual(await write(manager, path, body, 201, key), product);
    await write(owner, path, body, 409);
    const row = (await read(owner, path)).products.find(p => p.id === product.id);
    assert.equal(row.price_minor, 375);
    assert.equal(row.is_active, true);
    assert.deepEqual((await read(owner, path + "?q=mNg01")).products.map(p => p.id), [product.id]);
    assert.deepEqual((await read(owner, path + "?q=Test%20tea")).products.map(p => p.id), [product.id]);
    assert.deepEqual((await read(owner, path + "?q=no-such-item")).products, []);
    assert.equal(row.category_name, "Drinks");
    assert.equal(row.image_url, media.url);
    const detail = await read(owner, path + "/" + product.id);
    assert.equal(detail.product.name_en, "Green tea");
    assert.equal(detail.product.name_zh, "綠茶");
    assert.deepEqual(detail.menus.filter(menu => menu.selected).map(menu => menu.id), ["coffee-menu"]);
    assert.equal((await read(owner, "/catalog")).products.find(p => p.id === product.id).price_minor, 375);
  } finally {
    if (product) await prepare("DELETE FROM products WHERE id=?", product.id).run();
    await prepare("DELETE FROM price_lists WHERE id='manage-test-normal'").run();
  }
});

test("POS product management edits product sections, protects concurrent changes, and counts matching chips", async () => {
  const profile = await newProfile("Manage detail", {catalog_mode:"category"});
  const token = await start(profile);
  const id="detail-example", path="/manage/products/"+id;
  const list=chip=>read(token,"/manage/products?q=Detail%20fixture&chip="+chip);
  const detail=()=>read(token,path);
  const edit=async(section,changes,expected=200,rev=null,key=randomUUID())=>write(token,path,
    {section,changes,revision:rev??(await detail()).revision},expected,key,"PATCH");
  await db.batch([
    prepare("INSERT INTO price_lists(id,business_id,name,is_normal) SELECT 'detail-normal','cafe','Normal Rate',1 WHERE NOT EXISTS(SELECT 1 FROM price_lists WHERE business_id='cafe' AND is_normal=1)"),
    prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES(?,'cafe','drinks','Detail fixture','detail-fixture',0)",id),
    prepare("INSERT INTO printers(id,business_id,printer_name,printer_type,group_item_by) VALUES('detail-k','cafe','Kitchen','KOT Printer','Order'),('detail-l','cafe','Labels','Label Printer','Quantity')"),
    ...["cover","gallery","new"].map(key=>prepare("INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES(?,'cafe',?,'photo.png','image/png',100)","detail-"+key,"detail/"+key)),
  ]);
  try {
    const first=await detail();
    assert.equal(first.product.id,id);
    await read(token,"/manage/products/other-product",404);
    const chips=await list("no_price");
    assert.deepEqual(chips.counts,{all:1,published:1,unpublished:0,favorite:0,missing_photo:1,no_price:1,multiple_price:0,modifiers:0});
    await read(token,"/manage/products?chip=unknown",400);
    const basic={name_km:"Detail fixture",name_en:"Detail fixture tea",name_zh:"",code:"DETAIL",description:"Iced tea",unit:"cup",
      price_minor:250,is_available:false,is_featured:true,category_id:"drinks",revenue_group:"general"};
    const key=randomUUID();
    await edit("basic",basic,200,first.revision,key);
    await edit("basic",basic,200,first.revision,key);
    await edit("basic",{...basic,unit:"bottle"},409,first.revision);
    await edit("basic",{...basic,category_id:"other-cat"},400);
    const portions=[{id:"small",labelKm:"Small",priceCents:2.5},{id:"large",labelKm:"Large",priceCents:4}];
    await edit("portions",{portions});
    const modifierGroups=[{id:"sugar",labelKm:"Sugar",required:true,multiple:false,options:[{id:"less",labelKm:"Less",priceCents:-0.5}]}];
    await edit("modifiers",{modifierGroups});
    await edit("pos",{allow_discount:false,allow_change_price:true,is_open_product:true,allow_free:false,allow_append_quantity:true,is_open_quantity:false,is_open_price:false});
    await edit("printers",{allow_send_to_kitchen:true,kitchen_ids:["detail-l"],label_ids:[]},400);
    await edit("printers",{allow_send_to_kitchen:true,kitchen_ids:["detail-k"],label_ids:["detail-l"]});
    await edit("menus",{ids:["main-menu"]},400);
    await edit("menus",{ids:["coffee-menu"]});
    await prepare("INSERT INTO menus(id,business_id,parent_id,slug,name_en,source) VALUES('detail-synced','cafe','main-menu','detail-synced','Synced','pos')").run();
    await edit("menus",{ids:["coffee-menu","detail-synced"]});
    assert.equal(await prepare("SELECT assigned_in_admin FROM menu_products WHERE menu_id='detail-synced' AND product_id=?",id).first("assigned_in_admin"),1);
    await edit("menus",{ids:["coffee-menu"]});
    assert.equal(await prepare("SELECT count(*) AS n FROM menu_product_exclusions WHERE menu_id='detail-synced' AND product_id=?",id).first("n"),1);
    await edit("menus",{ids:["coffee-menu","detail-synced"]});
    assert.equal(await prepare("SELECT count(*) AS n FROM menu_product_exclusions WHERE menu_id='detail-synced' AND product_id=?",id).first("n"),0);
    await prepare("INSERT INTO menus(id,business_id,parent_id,slug,name_en) VALUES('detail-leaf','cafe','coffee-menu','detail-leaf','Leaf')").run();
    await edit("menus",{ids:["coffee-menu","detail-leaf","detail-synced"]});
    await edit("menus",{remove_id:"detail-synced"});
    const remaining=(await detail()).menus.filter(menu=>menu.selected).map(menu=>menu.id).sort();
    assert.deepEqual(remaining,["coffee-menu","detail-leaf"]);
    assert.equal(await prepare("SELECT count(*) AS n FROM menu_product_exclusions WHERE menu_id='detail-synced' AND product_id=?",id).first("n"),1);
    await edit("menus",{remove_id:"detail-synced"},404);
    const beforeExternal=await detail();
    await prepare("DELETE FROM menu_products WHERE product_id=? AND menu_id='coffee-menu'",id).run();
    await edit("menus",{ids:[]},409,beforeExternal.revision);
    await edit("menus",{ids:["coffee-menu"]});
    await edit("photo",{media_id:"detail-cover"});
    await prepare("INSERT INTO product_images(product_id,media_id,business_id,sort_order) VALUES(?,'detail-gallery','cafe',1)",id).run();
    await edit("photo",{media_id:"detail-new"});
    const saved=await detail();
    assert.equal(saved.product.description,"Iced tea");
    assert.equal(saved.product.max_price,4);
    assert.equal(saved.product.is_open_product,1);
    assert.equal(saved.product.modifierGroups[0].options[0].priceCents,-0.5);
    assert.deepEqual(saved.prices.map(p=>[p.target_key,p.price_amount]),[["large",4],["small",2.5]]);
    assert.deepEqual(saved.photos.map(p=>p.id),["detail-new","detail-gallery"]);
    assert.deepEqual(saved.printers.filter(p=>p.selected).map(p=>p.id).sort(),["detail-k","detail-l"]);
    assert.equal(saved.menus.find(m=>m.id==="coffee-menu").selected,1);
    for(const chip of ["all","unpublished","favorite","multiple_price","modifiers"]){
      const result=await list(chip);assert.equal(result.counts[chip],1);
      assert.deepEqual(result.products.map(p=>p.id),[id]);
    }
    for(const chip of ["published","no_price","missing_photo"]){
      const result=await list(chip);assert.equal(result.counts[chip],0);assert.equal(result.products.length,0);
    }
    await edit("modifiers",{modifierGroups:[]});
    await edit("portions",{portions:[]});
    assert.equal((await detail()).prices[0].target_key,"base");
  } finally {
    await prepare("DELETE FROM products WHERE id=?",id).run();
    await prepare("DELETE FROM media WHERE id IN ('detail-cover','detail-gallery','detail-new')").run();
    await prepare("DELETE FROM printers WHERE id IN ('detail-k','detail-l')").run();
    await prepare("DELETE FROM menus WHERE id IN ('detail-synced','detail-leaf')").run();
    await prepare("DELETE FROM price_lists WHERE id='detail-normal'").run();
  }
});

test("POS product management protects transaction history and removes unpublished products from menus", async () => {
  const profile = await newProfile("Manage product removal", {catalog_mode:"category",table_mode:"disabled"});
  const token = await start(profile);
  const [unused, sold, ordered] = ["removal-unused", "removal-sold", "removal-ordered"];
  const orderId = "product-removal-order";
  let sale;
  const path = id => "/manage/products/" + id;
  const remove = (id, revision, expected=200, key=randomUUID()) =>
    write(token, path(id), {revision}, expected, key, "DELETE");
  const publicMenu = async () => status(await request("/api/public/businesses/cafe/menu", null), 200);
  await db.batch([unused,sold,ordered].map(id => prepare(
    "INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES(?,'cafe','coffee-category',?,?,1)",
    id,id,id)));
  try {
    const available = await read(token, "/catalog");
    assert.ok(available.products.some(row=>row.id===sold));
    const publicBefore = await publicMenu();
    assert.ok(publicBefore.products.some(row=>row.id===sold));
    sale = await write(token, "/sales", {lines:[coffee(1,{product_id:sold})]});
    await db.batch([
      prepare(`INSERT INTO orders(id,business_id,branch_id,table_id,posting_date,total_quantity,total_amount,currency,submission_id,submission_hash,order_number)
        VALUES(?,'cafe',?,'table-a','2026-12-03',1,1,'USD',?,?,'261203-998')`,orderId,main,orderId,orderId),
      prepare(`INSERT INTO order_products(order_id,line_number,product_id,quantity,price,price_list,total_amount)
        VALUES(?,1,?,1,1,'Normal Rate',1)`,orderId,ordered),
    ]);
    const product = await read(token, path(sold));
    assert.equal((await remove(sold, product.revision, 409)).code, "PRODUCT_IN_USE");
    assert.equal((await remove(ordered, (await read(token,path(ordered))).revision,409)).code, "PRODUCT_IN_USE");
    assert.equal((await read(token,path(sold))).product.is_available,1);
    await write(token,path(sold),{section:"unpublish",revision:product.revision,changes:{}},200,randomUUID(),"PATCH");
    assert.equal((await read(token,path(sold))).product.is_available,0);
    assert.ok((await read(token, "/catalog")).products.some(row=>row.id===sold));
    assert.ok(!(await publicMenu()).products.some(row=>row.id===sold));
    assert.equal(await prepare("SELECT product_id FROM sale_products WHERE sale_id=?",sale.id).first("product_id"),sold);
    const revision = (await read(token,path(unused))).revision;
    const key = randomUUID();
    assert.equal((await remove(unused,"stale",409)).code,"PRODUCT_CHANGED");
    assert.deepEqual(await remove(unused,revision,200,key),{id:unused,deleted:true});
    assert.deepEqual(await remove(unused,revision,200,key),{id:unused,deleted:true});
    await read(token,path(unused),404);
    assert.ok(!(await read(token, "/catalog")).products.some(row=>row.id===unused));
  } finally {
    if(sale) await prepare("DELETE FROM sales WHERE id=?",sale.id).run();
    await prepare("DELETE FROM orders WHERE id=?",orderId).run();
    await db.batch([unused,sold,ordered].map(id=>prepare("DELETE FROM products WHERE id=?",id)));
  }
});

test("POS product management pages through 20 products at a time", async () => {
  const profile = await newProfile("Manage pagination", {catalog_mode: "category"});
  const token = await start(profile);
  const ids = Array.from({length: 45}, (_, i) => "manage-scroll-" + String(i).padStart(2, "0"));
  try {
    await db.batch(ids.map(id => prepare(`INSERT INTO products(id,business_id,category_id,name,slug,price_cents)
      VALUES(?,'cafe','drinks',?,?,1)`, id, "Manage scroll " + id, id)));
    const pages = [];
    for (let page = 1; page <= 3; page++) {
      pages.push(await read(token, "/manage/products?q=Manage%20scroll&page=" + page + (page === 1 ? "" : "&page_size=20")));
    }
    assert.deepEqual(pages.map(page => page.products.length), [20,20,5]);
    assert.deepEqual(pages.map(page => page.has_more), [true,true,false]);
    assert.deepEqual(pages.flatMap(page => page.products.map(row => row.id)), ids);
  } finally {
    await prepare("DELETE FROM products WHERE business_id='cafe' AND id LIKE 'manage-scroll-%'").run();
  }
});

test("POS product management filters and sorts the whole catalog before paging", async () => {
  const profile = await newProfile("Manage filters", {catalog_mode: "category"});
  const token = await start(profile);
  const settings = await prepare("SELECT selling_settings_json FROM businesses WHERE id='cafe'").first("selling_settings_json");
  const ids = ["manage-filter-a", "manage-filter-b", "manage-filter-c", "manage-filter-d"];
  const [a,b,c,d] = ids;
  try {
    await db.batch([
      prepare(`UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.revenue_groups',json(?))
        WHERE id='cafe'`, JSON.stringify([
          {id: "general", name: "General", enabled: true},
          {id: "manage-disabled", name: "Old group", enabled: true},
        ])),
      prepare(`INSERT INTO categories(id,business_id,parent_id,name,slug,is_active) VALUES
        ('manage-filter-cat-a','cafe','drinks','Same category','manage-filter-cat-a',1),
        ('manage-filter-cat-b','cafe','drinks','Same category','manage-filter-cat-b',0)`),
      ...[
        [a,"Zebra","SORT02","manage-filter-cat-a","general",8,1,0,0,0,"2025-01-01"],
        [b,"Apple","SORT03","manage-filter-cat-a","general",2,1,1,0,1,"2025-01-03"],
        [c,"Apple","SORT01","manage-filter-cat-b","manage-disabled",2,0,1,1,0,"2025-01-02"],
        [d,"Mango","SORT04","manage-filter-cat-b","general",5,0,0,1,1,"2025-01-04"],
      ].map(([id,name,code,category,revenue,price,available,featured,open,kitchen,created]) => prepare(
        `INSERT INTO products(id,business_id,name,slug,code,category_id,revenue_group,price_cents,
          is_available,is_featured,is_open_product,allow_send_to_kitchen,created_at)
          VALUES(?,'cafe',?,?,?,?,?,?,?,?,?,?,?)`,
        id, "Manage filter " + name, id, code, category, revenue, price, available, featured, open, kitchen, created)),
      prepare(`INSERT INTO products(id,business_id,category_id,name,slug,price_cents)
        VALUES('manage-filter-foreign','other','other-cat','Manage filter Foreign','manage-filter-foreign',0)`),
    ]);
    // A group may be disabled after products have been assigned to it.
    await prepare(`UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,
      '$.revenue_groups[1].enabled',json('false')) WHERE id='cafe'`).run();
    const page = query => read(token, "/manage/products?q=Manage%20filter" + (query ? "&" + query : ""));
    const ordered = async query => (await page(query)).products.map(row => row.id);
    assert.deepEqual(await ordered("sort=name"), [b,c,d,a]);
    assert.deepEqual(await ordered("sort=name_desc"), [a,d,b,c]);
    assert.deepEqual(await ordered("sort=code"), [c,a,b,d]);
    assert.deepEqual(await ordered("sort=newest"), [d,b,c,a]);
    assert.deepEqual(await ordered("sort=category"), [b,a,c,d]);
    assert.deepEqual(await ordered("sort=price_desc"), [a,d,b,c]);
    const pages = [];
    for (let number = 1; number <= 4; number++) pages.push(await page("sort=price_asc&page_size=1&page=" + number));
    assert.deepEqual(pages.flatMap(p => p.products.map(row => row.id)), [b,c,d,a]);
    assert.deepEqual(pages.map(p => p.has_more), [true,true,true,false]);
    assert.equal(pages[1].filter_options, undefined);
    const options = pages[0].filter_options;
    assert.equal(options.categories.find(row => row.id === "manage-filter-cat-b").is_active, 0);
    assert.equal(options.revenue_groups.find(row => row.id === "manage-disabled").enabled, false);
    assert.ok(!options.categories.some(row => row.id === "other-cat"));
    assert.deepEqual(await ordered("category_id=manage-filter-cat-b"), [c,d]);
    assert.deepEqual(await ordered("category_id=other-cat"), []);
    assert.deepEqual(await ordered("revenue_group=manage-disabled"), [c]);
    assert.deepEqual(await ordered("revenue_group=general"), [b,d,a]);
    for (const [key, positive, negative] of [
      ["is_available",[b,a],[c,d]], ["is_featured",[b,c],[d,a]],
      ["is_open_product",[c,d],[b,a]], ["allow_send_to_kitchen",[b,d],[c,a]],
    ]) {
      assert.deepEqual(await ordered(key + "=1"), positive);
      assert.deepEqual(await ordered(key + "=0"), negative);
      await read(token, "/manage/products?" + key + "=true", 400);
    }
    const combined = await page("category_id=manage-filter-cat-b&revenue_group=manage-disabled&is_available=0&is_featured=1&is_open_product=1&allow_send_to_kitchen=0&sort=price_asc");
    assert.deepEqual(combined.products.map(row => row.id), [c]);
    assert.equal(combined.products[0].is_available, false);
    assert.equal(combined.products[0].is_open_product, true);
    await read(token, "/manage/products?sort=__proto__", 400);
    await read(token, "/manage/products?sort=price_cents%20DESC", 400);
    await read(token, "/manage/products?category_id='", 400);
    await read(token, "/manage/products?revenue_group=bad%20group", 400);
    await read(token, "/manage/products?language=en%3B", 400);
    await db.batch([
      prepare("UPDATE products SET name_en=? WHERE id=?", "Manage filter Beta", a),
      prepare("UPDATE products SET name_en=? WHERE id=?", "Manage filter Zulu", b),
      prepare("UPDATE products SET name_en='   ' WHERE id=?", c),
      prepare("UPDATE products SET name_en='' WHERE id=?", d),
      prepare("UPDATE categories SET name_en='Z category' WHERE id='manage-filter-cat-a'"),
    ]);
    assert.deepEqual(await ordered("sort=name&language=en"), [c,a,d,b]);
    assert.deepEqual(await ordered("sort=category&language=en"), [c,d,a,b]);
    const localized = await page("category_id=manage-filter-cat-a&language=en");
    assert.equal(localized.products[0].category_name, "Z category");
  } finally {
    await prepare("DELETE FROM products WHERE id LIKE 'manage-filter-%'").run();
    await prepare("DELETE FROM categories WHERE id LIKE 'manage-filter-cat-%'").run();
    await prepare("UPDATE businesses SET selling_settings_json=? WHERE id='cafe'", settings).run();
  }
});

test("POS product management inherits category code series and replays generated codes once", async () => {
  const profile = await newProfile("Manage category codes", {catalog_mode: "category"});
  const token = await start(profile);
  const path = "/manage/products";
  const series = "manage-code-series", ownSeries = "manage-own-series";
  await db.batch([
    prepare("INSERT INTO price_lists(id,business_id,name,is_normal) SELECT 'manage-series-normal','cafe','Normal Rate',1 WHERE NOT EXISTS(SELECT 1 FROM price_lists WHERE business_id='cafe' AND is_normal=1)"),
    prepare(`INSERT INTO document_series(id,business_id,name,table_name,template,reset,digits)
      VALUES(?,'cafe','Manage codes','products','MNG-A-','continues',4),
      (?,'cafe','Manage child codes','products','MNG-B-','continues',4)`, series, ownSeries),
    prepare(`INSERT INTO categories(id,business_id,parent_id,name,slug,product_code_series_id)
      VALUES('manage-root','cafe',NULL,'Manage root','manage-root',?),
      ('manage-child','cafe','manage-root','Manage child','manage-child',NULL),
      ('manage-own','cafe','manage-root','Manage own','manage-own',?)`, series, ownSeries),
  ]);
  const products = [];
  try {
    const categories = (await read(token, "/manage/categories")).categories;
    const child = categories.find(row => row.id === "manage-child");
    assert.equal(child.product_code_series_id, null);
    assert.equal(child.effective_product_code_series_id, series);
    assert.equal(categories.find(row => row.id === "manage-own").effective_product_code_series_id, ownSeries);
    const body = {name: "Auto code product", category_id: child.id, price_minor: 100, currency: "USD"};
    const key = randomUUID();
    const first = await write(token, path, body, 201, key);
    products.push(first.id);
    assert.equal(first.code, "MNG-A-0001");
    assert.deepEqual(await write(token, path, body, 201, key), first);
    const concurrent = await Promise.all([1,2].map(i => write(token, path, {...body, name: "Concurrent auto code " + i}, 201)));
    products.push(...concurrent.map(row => row.id));
    assert.deepEqual(concurrent.map(row => row.code).sort(), ["MNG-A-0002", "MNG-A-0003"]);
    const manual = await write(token, path, {...body, code: "MNG-MANUAL"}, 201);
    products.push(manual.id);
    assert.equal(manual.code, "MNG-MANUAL");
    assert.equal(await prepare("SELECT current FROM document_series WHERE id=?", series).first("current"), 3);
    const overridden = await write(token, path, {...body, category_id: "manage-own"}, 201);
    products.push(overridden.id);
    assert.equal(overridden.code, "MNG-B-0001");
    await write(token, path, {...body, category_id: "drinks"}, 400);
    await write(token, path, {...body, category_id: "other-cat"}, 404);
    await write(token, path, {...body, code: 123}, 400);
  } finally {
    if (products.length) await db.batch(products.map(id => prepare("DELETE FROM products WHERE id=?", id)));
    await prepare("DELETE FROM categories WHERE id IN ('manage-child','manage-own')").run();
    await prepare("DELETE FROM categories WHERE id='manage-root'").run();
    await prepare("DELETE FROM document_series WHERE id IN (?,?)", series, ownSeries).run();
    await prepare("DELETE FROM price_lists WHERE id='manage-series-normal'").run();
  }
});


test("product require-select-employee saves, validates, and preserves the setting across older clients", async () => {
  const f = await saleTypeFixture("product-require-employee");
  const profile = await f.profile("Require employee catalog");
  const token = await start(profile, f.discovery);
  const body = { nameKm: "Employee selection product", revenueGroup: "general", categoryId: f.business + "_category", priceCents: 5 };
  const create = async (changes = {}) => status(await request("/api/admin/products", f.token, "POST", { ...body, ...changes }), 201);
  const plain = await create();
  const configured = await create({ nameKm: "Employee required", requireSelectEmployee: true });
  const path = `/api/admin/products/${configured.id}`;
  const detail = async () => (await status(await request(`/api/admin/catalog?productId=${configured.id}`, f.token), 200)).products[0];
  const catalog = async id => (await read(token, "/catalog")).products.find(product => product.id === id);
  assert.equal((await catalog(f.product)).require_select_employee, false);
  assert.equal((await catalog(plain.id)).require_select_employee, false);
  assert.equal((await detail()).requireSelectEmployee, 1);
  assert.equal((await catalog(configured.id)).require_select_employee, true);
  await status(await request(path, f.token, "PUT", { ...body, nameKm: "Renamed by older client" }), 200);
  assert.equal((await detail()).requireSelectEmployee, 1);
  for (const value of [false, 1, 0, true]) {
    await status(await request(path, f.token, "PUT", { ...body, requireSelectEmployee: value }), 200);
    assert.equal((await detail()).requireSelectEmployee, Number(value));
    assert.equal((await catalog(configured.id)).require_select_employee, Boolean(value));
  }
  for (const value of ["false", null, 2]) {
    await status(await request(path, f.token, "PUT", { ...body, requireSelectEmployee: value }), 400);
    await status(await request("/api/admin/products", f.token, "POST", { ...body, requireSelectEmployee: value }), 400);
  }
  const nativePath = `/manage/products/${configured.id}`;
  const native = await read(token, nativePath);
  assert.equal(native.product.require_select_employee, 1);
  const oldPosOptions = { allow_discount: true, allow_change_price: true, is_open_product: false, allow_free: true, allow_append_quantity: true, is_open_quantity: false, is_open_price: false };
  await write(token, nativePath, { section: "pos", revision: native.revision, changes: oldPosOptions }, 200, randomUUID(), "PATCH");
  assert.equal((await read(token, nativePath)).product.require_select_employee, 1);
  const current = await read(token, nativePath);
  await write(token, nativePath, { section: "pos", revision: current.revision, changes: { ...oldPosOptions, require_select_employee: false } }, 200, randomUUID(), "PATCH");
  assert.equal((await catalog(configured.id)).require_select_employee, false);
  const foreign = await saleTypeFixture("product-require-employee-foreign");
  await status(await request(path, foreign.token, "PUT", { ...body, requireSelectEmployee: true }), 404);
  assert.equal(await prepare("SELECT require_select_employee FROM products WHERE business_id=? AND id=?", f.business, configured.id).first("require_select_employee"), 0);
});

test("product allow-sale controls the POS catalog independently of eMenu publishing", async () => {
  const f = await saleTypeFixture("product-allow-sale");
  const profile = await f.profile("Allow sale catalog");
  const token = await start(profile, f.discovery);
  const body = { nameKm: "Sale option product", revenueGroup: "general", categoryId: f.business + "_category", priceCents: 5 };
  const create = async (changes = {}) => status(await request("/api/admin/products", f.token, "POST", { ...body, ...changes }), 201);
  const plain = await create();
  const configured = await create({ allowSale: false });
  const path = `/api/admin/products/${configured.id}`;
  const detail = async () => (await status(await request(`/api/admin/catalog?productId=${configured.id}`, f.token), 200)).products[0];
  const catalog = async id => (await read(token, "/catalog")).products.find(product => product.id === id);
  assert.equal((await catalog(f.product)).allow_sale, true);
  assert.equal((await catalog(plain.id)).allow_sale, true);
  assert.equal((await detail()).allowSale, 0);
  assert.equal(await catalog(configured.id), undefined);
  assert.deepEqual((await read(token, `/catalog?product_id=${configured.id}`)).products, []);
  await status(await request(path, f.token, "PUT", { ...body, nameKm: "Renamed by older client" }), 200);
  assert.equal((await detail()).allowSale, 0);
  for (const value of [true, 0, 1, false]) {
    await status(await request(path, f.token, "PUT", { ...body, allowSale: value }), 200);
    assert.equal((await detail()).allowSale, Number(value));
    assert.equal(Boolean(await catalog(configured.id)), Boolean(value));
  }
  for (const value of ["false", null, 2]) {
    await status(await request(path, f.token, "PUT", { ...body, allowSale: value }), 400);
    await status(await request("/api/admin/products", f.token, "POST", { ...body, allowSale: value }), 400);
  }
  const nativePath = `/manage/products/${configured.id}`;
  const native = await read(token, nativePath);
  assert.equal(native.product.allow_sale, 0);
  const oldPosOptions = { allow_discount: true, allow_change_price: true, is_open_product: false, allow_free: true, allow_append_quantity: true, is_open_quantity: false, is_open_price: false };
  await write(token, nativePath, { section: "pos", revision: native.revision, changes: oldPosOptions }, 200, randomUUID(), "PATCH");
  assert.equal((await read(token, nativePath)).product.allow_sale, 0);
  const current = await read(token, nativePath);
  await write(token, nativePath, { section: "pos", revision: current.revision, changes: { ...oldPosOptions, allow_sale: true } }, 200, randomUUID(), "PATCH");
  assert.equal((await catalog(configured.id)).allow_sale, true);
  const nativeBody = { name: "Native product", code: "ALLOWSALE1", category_id: body.categoryId, price_minor: 500, currency: "USD", allow_sale: false };
  const nativeCreated = await write(token, "/manage/products", nativeBody);
  const nativeList = await read(token, "/manage/products");
  assert.equal(nativeList.products.find(product => product.id === nativeCreated.id).allow_sale, false);
  assert.equal(await catalog(nativeCreated.id), undefined);
  const unpublished = await create({ isAvailable: false, allowSale: true });
  assert.equal((await catalog(unpublished.id)).allow_sale, true);
  await write(token, "/sales", { lines: [{ ...f.line, product_id: unpublished.id }] });
  await write(token, "/manage/products", { ...nativeBody, code: "INVALID", allow_sale: "false" }, 400);
  const foreign = await saleTypeFixture("product-allow-sale-foreign");
  await status(await request(path, foreign.token, "PUT", { ...body, allowSale: false }), 404);
  assert.equal((await detail()).allowSale, 1);
});

test("product active status defaults on, hides inactive products, and preserves history and older clients", async () => {
  const f = await saleTypeFixture("product-active-status");
  const token = await start(await f.profile("Status catalog"), f.discovery);
  const body = { nameKm: "Status product", revenueGroup: "general", categoryId: f.business + "_category", priceCents: 5 };
  const create = async changes => status(await request("/api/admin/products", f.token, "POST", { ...body, ...changes }), 201);
  const plain = await create({});
  const configured = await create({ isActive: false });
  const path = `/api/admin/products/${configured.id}`;
  const detail = async () => (await status(await request(`/api/admin/catalog?productId=${configured.id}`, f.token), 200)).products[0];
  const catalog = async () => (await read(token, "/catalog")).products;
  const publicMenu = async () => (await status(await request(`/api/public/businesses/${f.business}/menu`, null), 200)).products;
  assert.equal((await catalog()).find(product => product.id === f.product).is_active, true);
  assert.equal((await catalog()).find(product => product.id === plain.id).is_active, true);
  assert.equal((await detail()).isActive, 0);
  assert.equal((await detail()).isAvailable, 1);
  assert.ok(!(await catalog()).some(product => product.id === configured.id));
  assert.ok(!(await publicMenu()).some(product => product.id === configured.id));
  await status(await request(path, f.token, "PUT", { ...body, nameKm: "Older client edit" }), 200);
  assert.equal((await detail()).isActive, 0);
  for (const value of [true, 0, 1, false]) {
    await status(await request(path, f.token, "PUT", { ...body, isActive: value }), 200);
    assert.equal((await detail()).isActive, Number(value));
    assert.equal((await catalog()).some(product => product.id === configured.id), Boolean(value));
    assert.equal((await publicMenu()).some(product => product.id === configured.id), Boolean(value));
  }
  for (const value of ["inactive", null, 2]) {
    await status(await request(path, f.token, "PUT", { ...body, isActive: value }), 400);
    await status(await request("/api/admin/products", f.token, "POST", { ...body, isActive: value }), 400);
  }
  const nativePath = `/manage/products/${configured.id}`;
  const basic = { name_km: body.nameKm, name_en: "", name_zh: "", code: "", description: "", unit: "Unit", price_minor: 500,
    is_available: true, is_featured: false, category_id: body.categoryId, revenue_group: "general" };
  const edit = async changes => write(token, nativePath, { section: "basic", revision: (await read(token, nativePath)).revision, changes }, 200, randomUUID(), "PATCH");
  await edit(basic);
  assert.equal((await read(token, nativePath)).product.is_active, 0);
  await edit({ ...basic, is_active: true });
  assert.ok((await catalog()).some(product => product.id === configured.id));
  const nativeCreated = await write(token, "/manage/products", { name: "Inactive native product", code: "INACTIVE1", category_id: body.categoryId, price_minor: 500, currency: "USD", is_active: false });
  assert.ok((await read(token, "/manage/products?is_active=0")).products.some(product => product.id === nativeCreated.id && product.is_active === false));
  assert.ok(!(await catalog()).some(product => product.id === nativeCreated.id));
  await write(token, "/manage/products", { name: "Invalid status", is_active: "false" }, 400);
  // Deactivation must not remove an existing sale or its item snapshot.
  const bill = await write(token, "/sales", { lines: [f.line] });
  await status(await request(`/api/admin/products/${f.product}`, f.token, "PUT", { ...body, isActive: false }), 200);
  assert.equal((await read(token, `/sales/${bill.id}`)).lines[0].product_id, f.product);
  await write(token, "/sales", { lines: [f.line] }, 409);
  const foreign = await saleTypeFixture("product-active-status-foreign");
  await status(await request(path, foreign.token, "PUT", { ...body, isActive: false }), 404);
  assert.equal((await detail()).isActive, 1);
});



test("Admin Categories pages lists and loads only requested tree branches", async()=>{
  const f=await saleTypeFixture('category-pages'), foreign=await saleTypeFixture('category-pages-foreign');
  const root=f.business+'_category', grand=f.business+'_grand';
  await db.batch([
    ...Array.from({length:25},(_,i)=>prepare("INSERT INTO categories(id,business_id,parent_id,name,name_en,slug,is_active) VALUES (?,?,?, ?,?,?,?)",f.business+'_child_'+i,f.business,root,'Child '+String(i).padStart(2,'0'),'Child '+i,'child-'+i,i%2)),
    prepare("INSERT INTO categories(id,business_id,name,slug) VALUES (?,?,'Another root','root')",f.business+'_root',f.business),
    prepare("INSERT INTO categories(id,business_id,parent_id,name,slug) VALUES (?,?,?,'Grandchild','grandchild')",grand,f.business,f.business+'_child_0'),
  ]);
  const get=async(query='',expected=200)=>status(await request('/api/admin/categories'+(query?'?'+query:''),f.token),expected);
  const first=await get(),second=await get('page=2');
  assert.equal(first.page_size,20);assert.equal(first.categories.length,20);assert.equal(first.total,28);assert.equal(second.categories.length,8);
  assert.equal(new Set([...first.categories,...second.categories].map(c=>c.id)).size,28);
  assert.equal((await get('page_size=50')).categories.length,28);assert.equal((await get('page_size=100')).categories.length,28);
  const roots=await get('view=tree');assert.equal(roots.total,2);assert.ok(roots.categories.every(c=>c.parentId===null));
  const parent=roots.categories.find(c=>c.id===root);assert.equal(parent.childCount,25);assert.equal(parent.productCount,1);
  const children=await get('view=tree&parent_id='+root);assert.equal(children.total,25);assert.equal(children.categories.length,20);assert.ok(children.categories.every(c=>c.parentId===root));
  assert.equal((await get('view=tree&parent_id='+root+'&page=2')).categories.length,5);
  assert.equal((await get('view=tree&parent_id='+f.business+'_child_0')).categories[0].id,grand);
  assert.equal((await get('view=tree&q=Grandchild')).categories[0].id,grand);
  assert.equal((await get('active=0&parent_id='+root)).total,13);
  assert.equal((await get('view=tree&parent_id='+foreign.business+'_category')).total,0);
  const options=await status(await request('/api/admin/categories/options',f.token),200);assert.ok(options.categories.every(c=>c.id.startsWith(f.business+'_')));assert.equal(options.categories.length,28);assert.ok(Array.isArray(options.revenueGroups));
  for(const query of ['page_size=200','page=0','view=wrong','parent_id=bad!','sort=name;drop','active=3'])await get(query,400);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"productCategories\",\"catalog\"]' WHERE id=?",f.business).run();
  await get('',403);
});


test("Admin Product Overview inherits existing catalog plans and respects explicit page/module restrictions", async () => {
  const f=await saleTypeFixture('product-overview-plan');
  await db.batch([
    prepare("INSERT INTO subscription_plans(id,code,name,pos_enabled,features_json) VALUES (?,?,?,1,?)",f.business,f.business,'Existing catalog plan',JSON.stringify(['catalog'])),
    prepare("INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES (?,?,?,'active') ON CONFLICT(business_id) DO UPDATE SET plan_id=excluded.plan_id,status='active'",f.business,f.business,f.business),
  ]);
  const access=async()=>status(await request('/api/admin/workspace-access',f.token),200);
  const pages=(await access()).accessibleControlPages;
  for(const page of ['catalog','products','productCategories','productOverview'])assert.ok(pages.includes(page),page);
  await status(await request('/api/admin/products/overview',f.token),200);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"productOverview\"]' WHERE id=?",f.business).run();
  assert.ok(!(await access()).accessibleControlPages.includes('productOverview'));
  await status(await request('/api/admin/products/overview',f.token),403);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[]',disabled_control_modules_json='[\"products\"]' WHERE id=?",f.business).run();
  assert.ok(!(await access()).accessibleControlPages.includes('productOverview'));
  await status(await request('/api/admin/products/overview',f.token),403);
  await prepare("UPDATE businesses SET disabled_control_modules_json='[]' WHERE id=?",f.business).run();
  await prepare("UPDATE subscription_plans SET features_json='[]' WHERE id=?",f.business).run();
  assert.ok(!(await access()).accessibleControlPages.includes('productOverview'));
  await status(await request('/api/admin/products/overview',f.token),403);
});

test("Admin Product Overview isolates tenants, excludes deleted products and matches catalog drill-downs", async () => {
  const f = await saleTypeFixture('product-overview'), other = await saleTypeFixture('product-overview-other');
  const id = suffix => f.business + '_' + suffix;
  const zero=id('zero'), range=id('range'), gallery=id('gallery'), priced=id('priced'), deleted=id('deleted'), photo=id('photo'), menu=id('menu'), root=id('root'), printer=id('printer');
  await db.batch([
    ...[zero,range,gallery,priced,deleted].map(product=>prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES (?,?,?,? ,?,0)",product,f.business,f.business+'_category',product,product)),
    prepare('UPDATE products SET is_active=0,is_available=0,allow_sale=0 WHERE id=?',zero),
    prepare("UPDATE products SET max_price=12,image_url='https://example.test/photo.png' WHERE id=?",range),
    prepare('UPDATE products SET price_cents=3 WHERE id=?',gallery),
    prepare('UPDATE products SET is_featured=1 WHERE id=?',f.product),
    prepare("UPDATE products SET deleted_at=CURRENT_TIMESTAMP,updated_at='2099-01-01 00:00:00' WHERE id=?",deleted),
    prepare("INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES (?,?,?,'photo.png','image/png',10)",photo,f.business,f.business+'/photo.png'),
    prepare('INSERT INTO product_images(business_id,product_id,media_id) VALUES (?,?,?)',f.business,gallery,photo),
    prepare("INSERT INTO product_prices(business_id,price_list_id,product_id,target_key,price_amount) SELECT ?,id,?,'base',9 FROM price_lists WHERE business_id=? AND is_normal=1",f.business,priced,f.business),
    prepare("INSERT INTO menus(id,business_id,slug,name_km) VALUES (?,?,?,'Root')",root,f.business,root),
    prepare("INSERT INTO menus(id,business_id,parent_id,slug,name_km) VALUES (?,?,?,?,'Drinks')",menu,f.business,root,menu),
    prepare('INSERT INTO menu_products(business_id,menu_id,product_id) VALUES (?,?,?),(?,?,?)',f.business,menu,f.product,f.business,menu,gallery),
    prepare('INSERT INTO menu_product_exclusions(business_id,menu_id,product_id) VALUES (?,?,?)',f.business,menu,gallery),
    prepare("INSERT INTO printers(id,business_id,printer_name,printer_type,group_item_by) VALUES (?,?,'Bar','KOT Printer','Order')",printer,f.business),
    prepare('INSERT INTO product_printers(business_id,product_id,printer_id) VALUES (?,?,?)',f.business,f.product,printer),
    prepare('UPDATE businesses SET menu_cache_version=menu_cache_version+1 WHERE id=?',f.business),
  ]);
  async function requestResult() { return request('/api/admin/products/overview',f.token); }
  const summary = await status(await requestResult(),200);
  assert.equal(summary.counts.total,5); assert.equal(summary.counts.active,4);
  assert.equal(summary.counts.inactive,1); assert.equal(summary.counts.sellable,4);
  assert.equal(summary.counts.missingPhoto,3); assert.equal(summary.counts.missingPrice,1);
  assert.equal(summary.counts.saleDisabled,1); assert.equal(summary.counts.featured,1);
  assert.equal(summary.counts.missingMenu,4); assert.equal(summary.counts.missingPrinter,4);
  assert.equal(summary.structure.printers,1);
  assert.ok(summary.recent.length<=6); assert.ok(summary.recent.every(p=>p.id.startsWith(f.business+'_') && p.id!==deleted));
  assert.ok(summary.categories.every(c=>c.id.startsWith(f.business+'_')));
  for(const [key,query] of [['missingPhoto','missing_photo=1'],['missingPrice','missing_price=1'],['missingMenu','menu_assignment=unassigned'],['missingPrinter','printer_assignment=unassigned'],['sellable','active=1&allow_sale=1']]){
    const page=await status(await request('/api/admin/products?'+query,f.token),200);
    assert.equal(page.total,summary.counts[key],key);
  }
  await status(await request('/api/admin/products?menu_assignment=wrong',f.token),400);
  const foreign=await status(await request('/api/admin/products/overview',other.token),200);
  assert.equal(foreign.counts.total,1);assert.ok(foreign.recent.every(p=>p.id===other.product));
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"productOverview\"]' WHERE id=?",f.business).run();
  await status(await requestResult(),403);
  await status(await request('/api/admin/products',f.token),200);
});

test("Admin Product Overview returns a safe empty state and invalidates its summary cache on catalog revision",async()=>{
  const f=await saleTypeFixture('product-overview-empty');
  await prepare('DELETE FROM products WHERE business_id=?',f.business).run();
  const get=async()=>status(await request('/api/admin/products/overview',f.token),200);
  const empty=await get();
  assert.ok(Object.values(empty.counts).every(value=>value===0));
  assert.deepEqual(empty.recent,[]);assert.deepEqual(empty.categories,[]);assert.deepEqual(empty.revenueGroups,[]);
  await prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES (?,?,?,'New item','new-item',5)",f.product,f.business,f.business+'_category').run();
  await prepare('UPDATE businesses SET menu_cache_version=menu_cache_version+1 WHERE id=?',f.business).run();
  assert.equal((await get()).counts.total,1);
  await prepare("UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.tags',json(?)) WHERE id=?",JSON.stringify([{id:'overview-tag',name:'Featured tag',color:'#2563EB',enabled:true}]),f.business).run();
  await status(await request('/api/admin/document-tags/products/'+f.product,f.token,'PUT',{tag_ids:['overview-tag']}),200);
  assert.equal((await get()).counts.tagged,1);
  await status(await request('/api/admin/document-tags/products/'+f.product,f.token,'PUT',{tag_ids:[]}),200);
  assert.equal((await get()).counts.tagged,0);
  await db.batch(Array.from({length:8},(_,i)=>prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES (?,?,?,'Extra',?,1)",f.business+'_extra_'+i,f.business,f.business+'_category','extra-'+i)));
  await prepare('UPDATE businesses SET menu_cache_version=menu_cache_version+1 WHERE id=?',f.business).run();
  const bounded=await get();assert.equal(bounded.counts.total,9);assert.equal(bounded.recent.length,6);
});

test("Admin Products quick shortcuts filter matching rows before pagination",async()=>{
  const f=await saleTypeFixture('product-shortcuts'),foreign=await saleTypeFixture('product-shortcuts-foreign');
  const zero=f.business+'_zero',range=f.business+'_range',priced=f.business+'_priced',gallery=f.business+'_gallery',photo=f.business+'_photo';
  await db.batch([
    prepare("INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES (?,?,?,'photo.png','image/png',10)",photo,f.business,f.business+'/photo.png'),
    prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents,is_active,is_available) VALUES (?,?,?,'Zero','zero',0,0,0),(?,?,?,'Range','range',0,1,0),(?,?,?,'Priced','priced',0,1,1),(?,?,?,'Gallery','gallery',5,0,1)",zero,f.business,f.business+'_category',range,f.business,f.business+'_category',priced,f.business,f.business+'_category',gallery,f.business,f.business+'_category'),
    prepare("UPDATE products SET max_price=12,image_url='https://example.test/image.png' WHERE id=?",range),
    prepare('UPDATE products SET primary_media_id=? WHERE id=?',photo,priced),
    prepare('INSERT INTO product_images(business_id,product_id,media_id) VALUES (?,?,?)',f.business,gallery,photo),
    prepare("INSERT INTO product_prices(business_id,price_list_id,product_id,target_key,price_amount) SELECT ?,id,?,'base',8 FROM price_lists WHERE business_id=? AND is_normal=1",f.business,priced,f.business),
    prepare('UPDATE products SET is_featured=1 WHERE id=?',f.product),
    prepare('UPDATE businesses SET menu_cache_version=menu_cache_version+1 WHERE id=?',f.business),
  ]);
  const list=async(query='',token=f.token,expected=200)=>status(await request('/api/admin/products'+(query?'?'+query:''),token),expected);
  assert.equal((await list()).total,5);
  assert.equal((await list('published=1')).total,3);assert.equal((await list('published=0')).total,2);
  assert.equal((await list('active=1')).total,3);assert.equal((await list('active=0')).total,2);
  assert.deepEqual((await list('featured=1')).products.map(p=>p.id),[f.product]);
  const first=await list('missing_photo=1&page_size=1'),second=await list('missing_photo=1&page_size=1&page=2');
  assert.equal(first.total,2);assert.equal(first.has_more,true);assert.equal(first.products.length,1);
  assert.deepEqual(new Set([...first.products,...second.products].map(p=>p.id)),new Set([f.product,zero]));
  assert.equal((await list('missing_photo=0')).total,3);
  assert.deepEqual((await list('missing_price=1')).products.map(p=>p.id),[zero]);
  assert.equal((await list('missing_price=0')).total,4);
  assert.deepEqual((await list('missing_photo=1&active=0&category_id='+f.business+'_category')).products.map(p=>p.id),[zero]);
  assert.equal((await list('missing_price=1',foreign.token)).total,0);
  for(const query of ['missing_photo=true','missing_price=-1','featured=maybe'])await list(query,f.token,400);
});

test("Admin Products bulk actions preserve transactions and isolate assignments", async () => {
  const f=await saleTypeFixture('bulk-products'), other=await saleTypeFixture('bulk-products-other');
  const unused=f.business+'_unused', ordered=f.business+'_ordered', kot=f.business+'_kot', label=f.business+'_label', menu=f.business+'_menu', child=menu+'_child';
  await db.batch([
    ...[unused,ordered].map(id=>prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES (?,?,?,'Bulk',?,1)",id,f.business,f.business+'_category',id)),
    prepare("INSERT INTO printers(id,business_id,printer_name,printer_type,group_item_by) VALUES (?,?,'Kitchen','KOT Printer','Order'),(?,?,'Label','Label Printer','Quantity')",kot,f.business,label,f.business),
    prepare("INSERT INTO menus(id,business_id,slug,name_en) VALUES (?,?,'bulk','Group')",menu,f.business),
    prepare("INSERT INTO menus(id,business_id,parent_id,slug,name_en) VALUES (?,?,?,'child','Child')",child,f.business,menu),
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Bulk')",f.business+'_group',f.business,f.branch),
    prepare("INSERT INTO restaurant_tables(id,business_id,group_id,code,label,public_token) VALUES (?,?,?,'bulk','Bulk',?)",f.business+'_table',f.business,f.business+'_group',randomUUID()),
    prepare("INSERT INTO orders(id,business_id,branch_id,table_id,posting_date,total_quantity,total_amount,currency,submission_id,submission_hash,order_number) VALUES (?,?,?,?,'2026-12-10',1,1,'USD','bulk','bulk','261210-001')",f.business+'_order',f.business,f.branch,f.business+'_table'),
    prepare("INSERT INTO order_products(order_id,line_number,product_id,quantity,price,price_list,total_amount) VALUES (?,1,?,1,1,'Normal Rate',1)",f.business+'_order',ordered),
  ]);
  // Await the response before checking its body, as with other test helpers.
  const bulk=async(action,productIds,targetIds=[],expected=200,token=f.token)=>status(await request('/api/admin/products/bulk-actions',token,'POST',{action,productIds,targetIds}),expected);
  await bulk('assign-printer',[f.product,unused],[kot,label]);
  await bulk('assign-printer',[f.product,unused],[kot,label]);
  assert.equal(await prepare('SELECT count(*) AS n FROM product_printers WHERE business_id=?',f.business).first('n'),4);
  assert.equal(await prepare('SELECT allow_send_to_kitchen AS n FROM products WHERE id=?',unused).first('n'),1);
  await bulk('remove-printer',[unused],[kot]);
  assert.equal(await prepare('SELECT allow_send_to_kitchen AS n FROM products WHERE id=?',unused).first('n'),0);
  assert.equal(await prepare('SELECT count(*) AS n FROM product_printers WHERE business_id=? AND product_id=? AND printer_id=?',f.business,unused,label).first('n'),1);
  await bulk('assign-menu',[f.product,unused],[menu,child]);
  await bulk('assign-menu',[f.product,unused],[menu,child]);
  assert.equal(await prepare('SELECT count(*) AS n FROM menu_products WHERE business_id=?',f.business).first('n'),4);
  await bulk('remove-menu',[f.product],[child]);
  assert.equal(await prepare('SELECT count(*) AS n FROM menu_products WHERE business_id=? AND product_id=? AND menu_id=?',f.business,f.product,child).first('n'),0);
  assert.equal(await prepare('SELECT count(*) AS n FROM menu_products WHERE business_id=? AND product_id=? AND menu_id=?',f.business,f.product,menu).first('n'),1);
  assert.equal(await prepare('SELECT count(*) AS n FROM menu_products WHERE business_id=? AND product_id=?',f.business,unused).first('n'),2);
  await bulk('remove-menu',[f.product],[menu,child]);
  await bulk('remove-menu',[f.product],[menu,child]);
  assert.equal(await prepare('SELECT count(*) AS n FROM menu_products WHERE business_id=? AND product_id=?',f.business,f.product).first('n'),0);
  assert.equal(await prepare('SELECT count(*) AS n FROM menu_products WHERE business_id=? AND product_id=?',f.business,unused).first('n'),2);
  await bulk('remove-menu',[other.product],[menu],400);
  await bulk('remove-menu',[f.product],[menu],400,other.token);
  await bulk('remove-menu',[unused],[],400);
  await bulk('remove-menu',[unused],[other.business+'_missing'],400);
  await bulk('assign-printer',[other.product],[kot],400);
  await bulk('assign-menu',[f.product],[menu],400,other.token);
  await bulk('assign-menu',[f.product],[other.business+'_missing'],400);
  await bulk('delete',[],[],400);

  const editBulk=async(field,value,expected=200,productIds=[f.product,unused])=>status(await request('/api/admin/products/bulk-actions',f.token,'POST',{action:'bulk-edit',productIds,field,value}),expected);
  const previousRevision=await prepare('SELECT menu_cache_version AS n FROM businesses WHERE id=?',f.business).first('n');

  const editMany=async(changes,expected=200)=>status(await request('/api/admin/products/bulk-actions',f.token,'POST',{action:'bulk-edit',productIds:[f.product,unused],changes}),expected);
  await editMany([{field:'unit',value:'Pack'},{field:'rating',value:4.2},{field:'allow_discount',value:false}]);
  assert.equal(await prepare("SELECT count(*) AS n FROM products WHERE business_id=? AND unit='Pack' AND rating=4.2 AND allow_discount=0",f.business).first('n'),2);
  await editMany([{field:'unit',value:'Must not save'},{field:'rating',value:6}],400);
  assert.equal(await prepare('SELECT unit FROM products WHERE id=?',f.product).first('unit'),'Pack');
  await editMany([{field:'unit',value:'Must not save'},{field:'category_id',value:other.business+'_category'}],400);
  assert.equal(await prepare('SELECT unit FROM products WHERE id=?',f.product).first('unit'),'Pack');
  await editMany([{field:'unit',value:'A'},{field:'unit',value:'B'}],400);
  await editMany([],400);
  await editMany([null],400);

  await editBulk('unit','Bottle');
  assert.equal(await prepare("SELECT count(*) AS n FROM products WHERE business_id=? AND unit='Bottle'",f.business).first('n'),2);
  assert.ok(await prepare('SELECT menu_cache_version AS n FROM businesses WHERE id=?',f.business).first('n')>previousRevision);
  await editBulk('name_km','Bulk shared name');
  assert.equal(await prepare("SELECT count(*) AS n FROM products WHERE business_id=? AND name_km='Bulk shared name' AND name='Bulk shared name'",f.business).first('n'),2);
  await editBulk('description','Shared description');
  await editBulk('rating',4.5);await editBulk('rating',null);
  assert.equal(await prepare('SELECT rating FROM products WHERE id=?',f.product).first('rating'),null);
  await editBulk('sort_order',123);
  await editBulk('is_featured',true);
  assert.equal(await prepare('SELECT is_featured FROM products WHERE id=?',f.product).first('is_featured'),1);
  await editBulk('allow_sale',false);await editBulk('allow_sale',true);
  await editBulk('category_id',f.business+'_category');await editBulk('revenue_group','general');
  for(const [field,value] of [['business_id','foreign'],['id','different'],['price_cents',1],['unit=?; DELETE FROM products','x'],['allow_sale','false'],['rating',6],['sort_order',1.5],['unit','x'.repeat(41)],['name_km',''],['category_id',other.business+'_category'],['revenue_group','missing']])await editBulk(field,value,400);
  await editBulk('unit','Unchanged',400,[other.product]);
  assert.notEqual(await prepare('SELECT unit FROM products WHERE id=?',other.product).first('unit'),'Bottle');

  const profile=await f.profile('Bulk'), token=await start(profile,f.discovery);
  const sale=await write(token,'/sales',{lines:[f.line]});
  await editBulk('name_km','Updated after sale');
  assert.equal(await prepare('SELECT product_name FROM sale_products WHERE sale_id=?',sale.id).first('product_name'),'Bulk shared name');
  const result=await bulk('delete',[f.product,unused,ordered]);
  assert.deepEqual(result.deletedIds,[unused]);
  assert.deepEqual(new Set(result.softDeletedIds),new Set([f.product,ordered]));
  assert.equal(await prepare('SELECT count(*) AS n FROM products WHERE id=?',unused).first('n'),0);
  const retained=await prepare('SELECT deleted_at,is_active,allow_sale,is_available FROM products WHERE id=?',f.product).first();
  assert.ok(retained.deleted_at); assert.equal(retained.is_active,0);assert.equal(retained.allow_sale,0);assert.equal(retained.is_available,0);
  assert.ok(await prepare('SELECT id FROM sale_products WHERE sale_id=?',sale.id).first());
  assert.ok(await prepare('SELECT id FROM order_products WHERE order_id=?',f.business+'_order').first());
  assert.equal((await status(await request('/api/admin/products',f.token),200)).total,0);
  assert.ok(await prepare('SELECT id FROM products WHERE id=?',other.product).first());
});

test("Admin Products pages and filters the tenant catalog before paging and hides disabled modules", async () => {
  const f=await saleTypeFixture("admin-products-list"),foreign=await saleTypeFixture("admin-products-foreign");
  const child=f.business+"_child";
  await prepare("INSERT INTO categories(id,business_id,parent_id,name,slug) VALUES (?,?,?,'Child','child')",child,f.business,f.business+"_category").run();
  await db.batch(Array.from({length:44},(_,index)=>prepare(`INSERT INTO products(id,business_id,category_id,name,code,slug,price_cents,is_active,allow_sale,is_available)
    VALUES (?,?,?,?,?,?,?,?,?,?)`,f.business+"_"+index,f.business,index%2?child:f.business+"_category","List "+String(index).padStart(2,"0"),"CODE"+String(index).padStart(2,"0"),"list-"+index,index,index%2,index%2,1-index%2)));
  const list=async(query="",who=f.token,expected=200)=>status(await request("/api/admin/products"+(query?"?"+query:""),who),expected);
  const first=await list(),second=await list("page=2");
  assert.equal((await list("page_size=50")).products.length,45);assert.equal((await list("page_size=100")).products.length,45);
  assert.equal(first.page_size,20);assert.equal(first.products.length,20);assert.equal(first.total,45);assert.equal(first.has_more,true);
  assert.equal(new Set([...first.products,...second.products].map(row=>row.id)).size,40);
  assert.ok(first.products.every(row=>row.id.startsWith(f.business)));
  assert.equal(first.products.some(row=>Object.hasOwn(row,"portionsJson")),false);
  const filtered=await list("q=List&active=0&allow_sale=0&published=1&category_id="+f.business+"_category&sort=price&direction=desc");
  assert.equal(filtered.total,22);assert.equal(filtered.products[0].priceCents,42);
  assert.ok(filtered.products.every(row=>row.isActive===0&&row.allowSale===0&&row.isAvailable===1));
  assert.equal((await list("category_id="+f.business+"_category")).total,45);
  assert.equal((await list("category_id="+child)).total,22);
  assert.equal((await list("category_id="+foreign.business+"_category")).total,0);
  assert.equal((await list("q="+encodeURIComponent("' OR 1=1 --"))).total,0);
  const options=await status(await request("/api/admin/products/options",f.token),200);
  assert.equal(options.categories.length,2);assert.ok(options.categories.every(row=>row.id.startsWith(f.business)));
  assert.equal(options.categories.find(row=>row.id===child).productCount,22);
  assert.ok(options.revenueGroups.some(row=>row.id==="general"));
  // Assignment filters include submenus, honor exclusions, and never duplicate products.
  const rootMenu=f.business+"_menu",childMenu=f.business+"_submenu",foreignMenu=foreign.business+"_menu";
  const kot=f.business+"_kot",label=f.business+"_label",foreignPrinter=foreign.business+"_printer";
  await db.batch([
    prepare("INSERT INTO menus(id,business_id,slug,name_en) VALUES (?,?,?,'Root'),(?,?,?,'Foreign')",rootMenu,f.business,"root",foreignMenu,foreign.business,"foreign"),
    prepare("INSERT INTO menus(id,business_id,parent_id,slug,name_en) VALUES (?,?,?,'drinks','Drinks')",childMenu,f.business,rootMenu),
    prepare("INSERT INTO menu_products(business_id,menu_id,product_id) VALUES (?,?,?),(?,?,?),(?,?,?)",f.business,rootMenu,f.product,f.business,childMenu,f.product,f.business,childMenu,f.business+"_1"),
    prepare("INSERT INTO menu_product_exclusions(business_id,menu_id,product_id) VALUES (?,?,?)",f.business,childMenu,f.business+"_1"),
    prepare("INSERT INTO printers(id,business_id,printer_name,printer_type,group_item_by) VALUES (?,?,'Kitchen','KOT Printer','Order'),(?,?,'Labels','Label Printer','Quantity'),(?,?,'Foreign','Label Printer','Quantity')",kot,f.business,label,f.business,foreignPrinter,foreign.business),
    prepare("UPDATE products SET allow_send_to_kitchen=1 WHERE business_id=? AND id=?",f.business,f.business+"_1"),
    prepare("INSERT INTO product_printers(business_id,product_id,printer_id) VALUES (?,?,?),(?,?,?),(?,?,?)",f.business,f.product,label,f.business,f.business+"_1",kot,f.business,f.business+"_1",label),
    prepare("UPDATE businesses SET menu_cache_version=menu_cache_version+1 WHERE id=?",f.business),
  ]);
  assert.deepEqual((await list("menu_id="+rootMenu)).products.map(p=>p.id),[f.product]);
  assert.deepEqual((await list("menu_id="+childMenu)).products.map(p=>p.id),[f.product]);
  assert.equal((await list("menu_id="+foreignMenu)).total,0);
  assert.equal((await list("menu_id="+rootMenu+"&category_id="+f.business+"_category&printer_id="+label)).total,1);
  const assigned=await list("printer_assignment=assigned");assert.equal(assigned.total,2);assert.equal(new Set(assigned.products.map(p=>p.id)).size,2);
  assert.equal((await list("printer_id="+label)).total,2);assert.equal((await list("printer_id="+kot)).products[0].id,f.business+"_1");
  assert.equal((await list("printer_assignment=unassigned")).total,43);
  assert.equal((await list("q=List&printer_assignment=unassigned&active=1")).total,21);
  assert.equal((await list("printer_id="+foreignPrinter)).total,0);
  await list("printer_assignment=invalid",f.token,400);await list("menu_id=%27",f.token,400);await list("printer_id=%27",f.token,400);
  const assignmentOptions=await status(await request("/api/admin/products/options",f.token),200);
  assert.deepEqual(new Set(assignmentOptions.menus.map(m=>m.id)),new Set([rootMenu,childMenu]));
  assert.deepEqual(new Set(assignmentOptions.printers.map(p=>p.id)),new Set([kot,label]));
  const tag=f.business+"_tag";
  await prepare("UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.tags',json(?)) WHERE id=?",JSON.stringify([{id:tag,name:"VIP",color:"#2563EB",enabled:true}]),f.business).run();
  await prepare("INSERT INTO document_tags(business_id,table_name,document_id,tag_id) VALUES (?,'products',?,?)",f.business,f.product,tag).run();
  const tagged=await list("tag_id="+tag);assert.equal(tagged.total,1);assert.equal(tagged.products[0].id,f.product);assert.equal(tagged.products[0].tags[0].name,"VIP");
  assert.equal((await list("tag_id="+tag,foreign.token)).total,0);
  for(const query of ["sort=DROP", "direction=sideways", "page=0", "page_size=1000", "active=maybe", "tag_id=%27", "q="+"a".repeat(121)])await list(query,f.token,400);
  const created=await status(await request("/api/admin/products",f.token,"POST",{nameKm:"After cached count",categoryId:child,revenueGroup:"general",priceCents:3}),201);
  assert.ok(created.id);assert.equal((await list()).total,46);
  await prepare("UPDATE businesses SET disabled_control_modules_json='[\"products\"]',disabled_control_pages_json='[\"catalog\"]' WHERE id=?",f.business).run();
  await list("",f.token,403);await status(await request("/api/admin/products/options",f.token),403);
  assert.ok((await list("",foreign.token)).products.every(row=>row.id.startsWith(foreign.business)));
});

test("product POS options round-trip through the editor API and register catalog", async () => {
  const profile = await newProfile("Product POS options", { catalog_mode: "category", selected_ids: ["drinks"] });
  const token = await start(profile);
  const keys = ["allow_discount", "allow_change_price", "is_open_product", "allow_free", "allow_append_quantity", "is_open_quantity", "is_open_price"];
  const apiFlags = (row) => keys.map((key) => row[key]);
  const editorFlags = (row) => [row.allowDiscount, row.allowChangePrice, row.isOpenProduct, row.allowFree, row.allowAppendQuantity, row.isOpenQuantity, row.isOpenPrice];
  const catalog = async (id) => (await read(token, "/catalog")).products.find((row) => row.id === id);
  assert.deepEqual(apiFlags(await catalog("coffee")), [true, true, false, true, true, false, false]);

  await prepare(`INSERT INTO price_lists(id,business_id,name,is_normal)
    SELECT 'product-pos-options-normal','cafe','Normal Rate',1
    WHERE NOT EXISTS (SELECT 1 FROM price_lists WHERE business_id='cafe' AND is_normal=1)`).run();
  const body = { revenueGroup: "general", nameKm: "Product POS options", categoryId: "coffee-category", priceCents: 3 };
  const created = await status(await request("/api/admin/products", admin, "POST", body), 201);
  const createdIds = [created.id];
  const path = `/api/admin/products/${created.id}`;
  const detail = async () => {
    const page = await status(await request(`/api/admin/catalog?productId=${created.id}`, admin), 200);
    return page.products[0];
  };
  try {
    assert.deepEqual(editorFlags(await detail()), [1, 1, 0, 1, 1, 0, 0]);
    assert.deepEqual(apiFlags(await catalog(created.id)), [true, true, false, true, true, false, false]);
    const configured = await status(await request("/api/admin/products", admin, "POST", {
      ...body, nameKm: "Configured product", allowDiscount: false, allowChangePrice: false,
      isOpenProduct: true, allowFree: false, allowAppendQuantity: false, isOpenQuantity: true, isOpenPrice: true,
    }), 201);
    createdIds.push(configured.id);
    assert.deepEqual(apiFlags(await catalog(configured.id)), [false, false, true, false, false, true, true]);
    await status(await request(path, admin, "PUT", {
      ...body, allowDiscount: false, allowChangePrice: false, isOpenProduct: true, allowFree: false, allowAppendQuantity: false, isOpenQuantity: true, isOpenPrice: true,
    }), 200);
    assert.deepEqual(editorFlags(await detail()), [0, 0, 1, 0, 0, 1, 1]);
    assert.deepEqual(apiFlags(await catalog(created.id)), [false, false, true, false, false, true, true]);

    // Older clients that omit POS options must preserve the saved values.
    await status(await request(path, admin, "PUT", { ...body, nameKm: "Renamed product" }), 200);
    assert.deepEqual(editorFlags(await detail()), [0, 0, 1, 0, 0, 1, 1]);
    for (const field of ["allowDiscount", "allowChangePrice", "isOpenProduct", "allowFree", "allowAppendQuantity", "isOpenQuantity", "isOpenPrice"]) {
      for (const value of ["false", null, 2]) {
        await status(await request(path, admin, "PUT", { ...body, [field]: value }), 400);
        await status(await request("/api/admin/products", admin, "POST", { ...body, [field]: value }), 400);
      }
    }
    await status(await request(path, admin, "PUT", { ...body, allowFree: null }), 400);
    assert.deepEqual(apiFlags(await catalog(created.id)), [false, false, true, false, false, true, true]);

    await status(await request(path, admin, "PUT", {
      ...body, allowDiscount: true, allowChangePrice: true, isOpenProduct: false, allowFree: true, allowAppendQuantity: true, isOpenQuantity: false, isOpenPrice: false,
    }), 200);
    assert.deepEqual(apiFlags(await catalog(created.id)), [true, true, false, true, true, false, false]);
    // Numeric checkbox values remain compatible, and open-price is independent of open-product.
    await status(await request(path, admin, "PUT", {
      ...body, allowAppendQuantity: 0, isOpenQuantity: 1, isOpenPrice: 1,
    }), 200);
    assert.deepEqual(editorFlags(await detail()), [1, 1, 0, 1, 0, 1, 1]);
    assert.deepEqual(apiFlags(await catalog(created.id)), [true, true, false, true, false, true, true]);
    await prepare("INSERT INTO menu_products(business_id,menu_id,product_id) VALUES ('cafe','coffee-menu',?)", created.id).run();
    const menuProfile = await newProfile("Product quantity price menu", { catalog_mode: "menu", selected_ids: ["main-menu"] });
    const menuToken = await start(menuProfile);
    for (const path of ["/catalog", "/catalog?menu_id=coffee-menu"]) {
      const row = (await read(menuToken, path)).products.find(row => row.id === created.id);
      assert.deepEqual(apiFlags(row), [true, true, false, true, false, true, true]);
    }
    const foreign = await status(await request("/api/auth/login", null, "POST", {
      email: emailFor("stranger"), passwordProof: proofFor(emailFor("stranger")), authVersion: version,
    }), 200);
    await status(await request(path, foreign.token, "PUT", body), 404);
  } finally {
    await prepare("DELETE FROM products WHERE business_id='cafe' AND id IN (SELECT value FROM json_each(?))", JSON.stringify(createdIds)).run();
    await prepare("DELETE FROM price_lists WHERE id='product-pos-options-normal'").run();
  }
});

test("POS catalog exposes uploaded and external menu/category photos", async () => {
  const menuProfile = await newProfile("Menu photos", {
    catalog_mode: "menu", selected_ids: ["main-menu", "food-menu"],
  });
  const categoryProfile = await newProfile("Category photos", {
    catalog_mode: "category", selected_ids: ["drinks"],
  });
  await db.batch([
    prepare("INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES ('catalog-menu-photo','cafe','cafe/menu photos/coffee.webp','coffee.webp','image/webp',100)"),
    prepare("UPDATE menus SET image_url='https://external.test/main.jpg' WHERE id='main-menu'"),
    prepare("UPDATE menus SET image_media_id='catalog-menu-photo',image_url='https://old.test/coffee.jpg' WHERE id='coffee-menu'"),
    prepare("UPDATE categories SET image_media_id='catalog-menu-photo' WHERE id='drinks'"),
  ]);
  try {
    const menuToken = await start(menuProfile);
    const menus = (await read(menuToken, "/catalog")).nodes;
    assert.equal(menus.find(row => row.id === "main-menu").image_url, "https://external.test/main.jpg");
    assert.equal(menus.find(row => row.id === "coffee-menu").image_url, "https://media.test/cafe/menu%20photos/coffee.webp");
    assert.equal(menus.find(row => row.id === "food-menu").image_url, null);
    const scoped = await read(menuToken, "/catalog?menu_id=coffee-menu");
    assert.equal(scoped.nodes[0].image_url, "https://media.test/cafe/menu%20photos/coffee.webp");
    assert.equal("image_object_key" in scoped.nodes[0], false);
    const categories = (await read(await start(categoryProfile), "/catalog")).nodes;
    assert.equal(categories.find(row => row.id === "drinks").image_url, "https://media.test/cafe/menu%20photos/coffee.webp");
    assert.equal(categories.find(row => row.id === "coffee-category").image_url, null);
  } finally {
    await db.batch([
      prepare("UPDATE menus SET image_url=NULL,image_media_id=NULL WHERE id IN ('main-menu','coffee-menu')"),
      prepare("UPDATE categories SET image_url=NULL,image_media_id=NULL WHERE id='drinks'"),
      prepare("DELETE FROM media WHERE id='catalog-menu-photo'"),
    ]);
  }
});

test("POS catalog scopes products and nodes to a menu or submenu", async () => {
  const profile = await newProfile("Menu catalog filter", {
    catalog_mode: "menu", selected_ids: ["main-menu"],
  });
  const token = await start(profile);
  const catalog = (query = "", expected = 200) => read(token, "/catalog" + query, expected);
  await db.batch([
    prepare("INSERT INTO menus(id,business_id,parent_id,slug,name_en) VALUES ('nested-test','cafe','coffee-menu','nested-test','Nested'),('empty-test','cafe','main-menu','empty-test','Empty')"),
    prepare("INSERT INTO menu_products(business_id,menu_id,product_id) VALUES ('cafe','main-menu','coffee'),('cafe','nested-test','food-product')"),
  ]);
  try {
    const root = await catalog("?menu_id=main-menu");
    const conditional = (path, etag) => request(prefix + path, token, "GET", undefined, undefined, { "if-none-match": etag });
    const warm = await request(prefix + "/catalog?menu_id=main-menu", token);
    assert.equal(warm.headers.get("x-catalog-cache"), "HIT");
    assert.equal(warm.headers.get("cache-control"), "private, no-store");
    const etag = warm.headers.get("etag");
    assert.ok(etag);
    assert.equal((await conditional("/catalog?menu_id=main-menu", etag)).status, 304);
    assert.equal((await conditional("/catalog?menu_id=coffee-menu", etag)).status, 200);
    assert.equal((await conditional("/catalog?menu_id=main-menu&page_size=1", etag)).status, 200);
    assert.deepEqual(root.products.map(row => row.id).sort(), ["coffee", "food-product"]);
    const sortOrders = (await prepare("SELECT id,sort_order FROM products WHERE id IN ('coffee','food-product')").all()).results;
    assert.deepEqual(
      Object.fromEntries(root.products.map(product => [product.id, product.sort_order])),
      Object.fromEntries(sortOrders.map(product => [product.id, product.sort_order])),
    );
    assert.deepEqual(root.products.find(row => row.id === "coffee").menu_ids.toSorted(), ["coffee-menu", "main-menu"]);
    assert.deepEqual(
      Object.fromEntries(root.nodes.map(row => [row.id, row.parent_id])),
      { "main-menu": null, "coffee-menu": "main-menu", "nested-test": "coffee-menu", "empty-test": "main-menu" },
    );
    const submenu = await catalog("?menu_id=coffee-menu");
    assert.deepEqual(
      Object.fromEntries(submenu.nodes.map(row => [row.id, row.parent_id])),
      { "coffee-menu": null, "nested-test": "coffee-menu" },
    );
    assert.deepEqual(
      Object.fromEntries(submenu.products.map(row => [row.id, row.menu_ids])),
      { coffee: ["coffee-menu"], "food-product": ["nested-test"] },
    );
    const first = await catalog("?menu_id=coffee-menu&page=1&page_size=1");
    const second = await catalog("?menu_id=coffee-menu&page=2&page_size=1");
    assert.equal(first.has_more, true);
    assert.equal(second.has_more, false);
    assert.deepEqual(first.nodes, second.nodes);
    assert.deepEqual([...first.products, ...second.products].map(row => row.id).sort(), ["coffee", "food-product"]);
    assert.deepEqual((await catalog("?menu_id=empty-test")).products, []);
    assert.deepEqual(await catalog(), root);
    await prepare("UPDATE businesses SET menu_cache_version=menu_cache_version+1 WHERE id='cafe'").run();
    assert.equal((await conditional("/catalog?menu_id=main-menu", etag)).status, 200);
    await catalog("?menu_id=food-menu", 404);
    await catalog("?menu_id=missing-menu", 404);
    await catalog("?menu_id=", 400);
    const categoryProfile = await newProfile("Category without menu filter", { catalog_mode: "category" });
    const categoryToken = await start(categoryProfile);
    const categoryCatalog = await read(categoryToken, "/catalog");
    const coffee = categoryCatalog.products.find(row => row.id === "coffee");
    assert.deepEqual(coffee.menu_labels.map(menu => menu.name_en).sort(), ["Coffee", "Menu"]);
    assert.deepEqual(Object.fromEntries(coffee.menu_labels.map(menu => [menu.id, menu.ancestor_ids.toSorted()])), {
      "coffee-menu": ["main-menu"], "main-menu": [],
    });
    const nestedMenu = categoryCatalog.products.find(row => row.id === "food-product")
      .menu_labels.find(menu => menu.id === "nested-test");
    assert.deepEqual(nestedMenu.ancestor_ids.toSorted(), ["coffee-menu", "main-menu"]);
    assert.deepEqual(coffee.menu_ids, []);
    await read(categoryToken, "/catalog?menu_id=main-menu", 400);
  } finally {
    await db.batch([
      prepare("DELETE FROM menu_products WHERE business_id='cafe' AND menu_id IN ('main-menu','nested-test') AND product_id IN ('coffee','food-product')"),
      prepare("DELETE FROM menus WHERE id IN ('nested-test','empty-test')"),
    ]);
  }
});

test("a POS default menu must be a selected top-level menu", async () => {
  const config = { catalog_mode: "menu", selected_ids: ["main-menu", "food-menu"] };
  const profile = await newProfile("Default menu", { ...config, default_menu_id: "main-menu" });
  const token = await start(profile);
  assert.equal(profile.config.default_menu_id, "main-menu");
  assert.equal((await read(token, "/context")).profile.config.default_menu_id, "main-menu");

  const patch = (overrides, expected) => adminWrite("/profiles/" + profile.id, "PATCH", {
    config: profileConfig({ ...config, ...overrides }),
  }, expected);
  await patch({ selected_ids: ["food-menu"], default_menu_id: "main-menu" }, 400);
  await patch({ selected_ids: ["coffee-menu"], default_menu_id: "coffee-menu" }, 400);
  await patch({ selected_ids: null, default_menu_id: "main-menu" }, 400);
  await patch({ catalog_mode: "category", selected_ids: null, default_menu_id: "main-menu" }, 400);

  const bill = await write(token, "/sales", { lines: [coffee()] });
  const pending = await patch({
    default_menu_id: "food-menu",
    prompt_guest_cover: true,
  }, 200);
  assert.equal(pending.config.default_menu_id, "main-menu");
  assert.equal(pending.pending_config.default_menu_id, "food-menu");
  const current = (await read(token, "/context")).profile.config;
  assert.equal(current.default_menu_id, "food-menu");
  assert.equal(current.prompt_guest_cover, true);
  await patch({ default_menu_id: "food-menu", prompt_guest_cover: false }, 200);
  assert.equal((await read(token, "/context")).profile.config.prompt_guest_cover, false);
  await write(token, "/sales/" + bill.id + "/cancel", { revision: bill.revision, reason: "Test" }, 200);
  assert.equal((await read(token, "/context")).profile.config.default_menu_id, "food-menu");

  await patch({ selected_ids: ["main-menu"], default_menu_id: null }, 200);
  const narrowBill = await write(token, "/sales", { lines: [coffee()] });
  await patch({ selected_ids: ["food-menu"], default_menu_id: "food-menu" }, 200);

  const menuConfig = (await read(token, "/context")).profile.config;
  assert.deepEqual(menuConfig.selected_ids, ["food-menu"]);
  assert.equal(menuConfig.default_menu_id, "food-menu");
  await read(token, "/catalog?menu_id=main-menu", 404);
  const food = await read(token, "/catalog?menu_id=food-menu");
  assert.deepEqual(food.products.map(({ id }) => id), ["food-product"]);
  const updated = await write(token, "/sales/" + narrowBill.id, {
    revision: narrowBill.revision,
    lines: [coffee(), { product_id: "food-product", quantity: 1 }],
  }, 200, randomUUID(), "PATCH");
  assert.deepEqual(updated.lines.map(({ product_id }) => product_id), ["coffee", "food-product"]);

  await write(token, "/sales/" + narrowBill.id + "/cancel", {
    revision: updated.revision, reason: "Test",
  }, 200);
  const promoted = (await read(token, "/context")).profile.config;
  assert.deepEqual(promoted.selected_ids, ["food-menu"]);
  assert.equal(promoted.default_menu_id, "food-menu");
  await read(token, "/catalog?menu_id=main-menu", 404);

  await prepare("UPDATE pos_profiles SET config_json=json_remove(config_json,'$.default_menu_id') WHERE id=?", profile.id).run();
  assert.equal((await read(token, "/context")).profile.config.default_menu_id, null);
});


test("POS reload applies category and menu edits during an open cashier shift", async () => {
  const config = { cashier_shift_enabled: true, catalog_mode: "category", selected_ids: ["drinks"] };
  const profile = await newProfile("Reload live catalog", config);
  const token = await start(profile);
  const shift = await write(token, "/cashier-shifts", {});
  const bill = await write(token, "/sales", { lines: [coffee()] });
  const billPath = "/sales/" + bill.id;
  const patch = changes => adminWrite("/profiles/" + profile.id, "PATCH", {
    config: profileConfig({ ...config, ...changes }),
  }, 200);
  const warm = await request(prefix + "/catalog", token);
  const previousTag = warm.headers.get("etag");
  assert.ok(previousTag);
  assert.deepEqual((await warm.json()).products.map(({ id }) => id), ["coffee"]);

  const saved = await patch({ selected_ids: ["food"] });
  assert.deepEqual(saved.config.selected_ids, ["drinks"]);
  assert.deepEqual(saved.pending_config.selected_ids, ["food"]);
  const current = await read(token, "/context");
  assert.equal(current.cashier_shift.id, shift.id);
  assert.deepEqual(current.profile.config.selected_ids, ["food"]);
  const fetched = await request(prefix + "/catalog", token, "GET", undefined, undefined,
    { "If-None-Match": previousTag });
  assert.equal(fetched.status, 200);
  assert.notEqual(fetched.headers.get("etag"), previousTag);
  const category = await fetched.json();
  assert.deepEqual(category.nodes.map(({ id }) => id), ["food"]);
  assert.deepEqual(category.products.map(({ id }) => id), ["food-product"]);
  assert.deepEqual((await read(token, "/catalog?product_id=coffee")).products, []);

  const lines = [coffee(), { product_id: "food-product", quantity: 1 }];
  const updated = await write(token, billPath, { revision: bill.revision, lines }, 200, randomUUID(), "PATCH");
  assert.deepEqual(updated.lines.map(({ product_id }) => product_id), ["coffee", "food-product"]);

  await patch({ catalog_mode: "menu", selected_ids: ["main-menu"], default_menu_id: "main-menu" });
  const menuContext = await read(token, "/context");
  assert.equal(menuContext.profile.config.catalog_mode, "menu");
  assert.equal(menuContext.profile.config.default_menu_id, "main-menu");
  const menu = await read(token, "/catalog?menu_id=main-menu");
  assert.deepEqual(menu.nodes.map(({ id }) => id).sort(), ["coffee-menu", "main-menu"]);
  assert.deepEqual(menu.products.map(({ id }) => id), ["coffee"]);
  assert.equal(menu.default_menu_id, "main-menu");

  const bothMenus = { catalog_mode: "menu", selected_ids: ["main-menu", "food-menu"] };
  await patch({ ...bothMenus, default_menu_id: "main-menu" });
  const twoMenus = await request(prefix + "/catalog", token);
  const twoMenusTag = twoMenus.headers.get("etag");
  assert.ok(twoMenusTag);
  assert.deepEqual((await twoMenus.json()).selected_ids, bothMenus.selected_ids);
  await patch({ ...bothMenus, default_menu_id: "food-menu" });
  const changedDefault = await request(prefix + "/catalog", token, "GET", undefined, undefined,
    { "If-None-Match": twoMenusTag });
  assert.equal(changedDefault.status, 200);
  const newTag = changedDefault.headers.get("etag");
  assert.notEqual(newTag, twoMenusTag);
  assert.equal((await changedDefault.json()).default_menu_id, "food-menu");
  assert.equal((await request(prefix + "/catalog", token, "GET", undefined, undefined,
    { "If-None-Match": newTag })).status, 304);

  const retained = await write(token, billPath, { revision: updated.revision, lines }, 200, randomUUID(), "PATCH");
  assert.deepEqual(retained.lines.map(({ product_id }) => product_id), ["coffee", "food-product"]);
  await write(token, billPath + "/cancel", { revision: retained.revision, reason: "Test" }, 200);
  await closeShift(token, shift, await reconciliation(token, shift));
});

test("POS sales store discounted tax levels, aggregate lines and reverse the saved amounts", async () => {
  const inclusive = { ...compoundTax, id: "inclusive", tax_mode: "inclusive" };
  const profile = await newProfile("Rule pricing", {
    working_day_enabled: false, cashier_shift_enabled: false,
    tax_rules: [compoundTax, inclusive], default_tax_rule_id: compoundTax.id,
  });
  const token = await start(profile);
  await write(token, "/sales", { lines: [coffee(1, { discount_minor: 252 })] }, 400);
  const draft = await write(token, "/sales", { lines: [coffee(4), coffee()] });
  const updated = await write(token, `/sales/${draft.id}`, {
    revision: draft.revision,
    lines: [coffee(4, { discount_minor: 104 }), coffee()],
  }, 200, randomUUID(), "PATCH");
  const amounts = (row) => Object.fromEntries(Object.keys(discountedLine).map(key => [key, row[key]]));
  assert.deepEqual(amounts(updated.lines[0]), discountedLine);
  assert.deepEqual(amounts(updated), {
    subtotal_minor: 1255, discount_minor: 104,
    tax_1_amount: 115, tax_2_amount: 69, tax_3_amount: 27,
    tax_minor: 211, total_tax_amount: 211, total_minor: 1362, total_amount: 1362,
  });
  const paid = await write(token, `/sales/${draft.id}/checkout`, {
    revision: updated.revision, expected_total_minor: 1362, payments: [cashPayment(1362)],
  }, 200);
  assert.deepEqual(amounts(paid), amounts(updated));
  assert.deepEqual(paid.tax_rule, compoundTax);
  const reversed = await write(token, `/sales/${draft.id}/reverse`, { reason: "Full refund" });
  assert.deepEqual(amounts(reversed), Object.fromEntries(Object.entries(amounts(paid)).map(([key, value]) => [key, -value])));
  assert.deepEqual(amounts(reversed.lines[0]), Object.fromEntries(Object.entries(discountedLine).map(([key, value]) => [key, -value])));
  assert.deepEqual(reversed.tax_rule, compoundTax);

  await adminWrite(`/profiles/${profile.id}`, "PATCH", {
    config: profileConfig({ default_tax_rule_id: inclusive.id }),
  }, 200);
  const inclusiveBill = await write(token, "/sales", { lines: [coffee(4)] });
  assert.deepEqual(amounts(inclusiveBill.lines[0]), {
    subtotal_minor: 852, discount_minor: 0,
    tax_1_amount: 85, tax_2_amount: 47, tax_3_amount: 20,
    tax_minor: 152, total_tax_amount: 152, total_minor: 1004, total_amount: 1004,
  });
  await write(token, `/sales/${inclusiveBill.id}/cancel`, {
    revision: inclusiveBill.revision, reason: "Test complete",
  }, 200);
});

test("POS sales change and remove tax rules and preserve the selection at checkout", async () => {
  const exempt = { ...compoundTax, id: "exempt", tax_name: "No tax",
    tax_1_rate: 0, tax_2_rate: 0, tax_3_rate: 0 };
  const profile = await newProfile("Sale tax selection", {
    working_day_enabled: false, cashier_shift_enabled: false,
    tax_rules: [compoundTax, exempt], default_tax_rule_id: compoundTax.id,
  });
  const token = await start(profile);
  await write(token, "/sales", { lines: [coffee()], tax_rule_id: "missing" }, 400);
  const draft = await write(token, "/sales", { lines: [coffee()], tax_rule_id: exempt.id });
  assert.deepEqual(draft.tax_rule, exempt);
  assert.equal(draft.tax_minor, 0);
  assert.equal(draft.total_minor, 251);
  const taxed = await write(token, `/sales/${draft.id}`, {
    revision: draft.revision, lines: [coffee()], tax_rule_id: compoundTax.id,
  }, 200, randomUUID(), "PATCH");
  assert.deepEqual(taxed.tax_rule, compoundTax);
  assert.ok(taxed.tax_minor > 0);
  const removed = await write(token, `/sales/${draft.id}`, {
    revision: taxed.revision, lines: [coffee()], tax_rule_id: exempt.id,
  }, 200, randomUUID(), "PATCH");
  const edited = await write(token, `/sales/${draft.id}`, {
    revision: removed.revision, lines: [coffee(2)],
  }, 200, randomUUID(), "PATCH");
  assert.deepEqual(edited.tax_rule, exempt);
  assert.equal(edited.tax_minor, 0);
  assert.equal(edited.total_minor, 502);
  const paid = await write(token, `/sales/${draft.id}/checkout`, {
    revision: edited.revision, expected_total_minor: 502, payments: [cashPayment(502)],
  }, 200);
  assert.deepEqual(paid.tax_rule, exempt);
  assert.equal(paid.total_minor, 502);
  assert.equal(paid.business_id, "cafe");
  assert.equal(paid.additional_table_bill, false);
  assert.equal(paid.lines[0].sale_id, paid.id);
  assert.equal(paid.payments[0].sale_id, paid.id);
});

test("line edits reprice the base with modifiers and settle complimentary items", async () => {
  const profile = await newProfile("Edited items", {
    working_day_enabled: false, cashier_shift_enabled: false,
  });
  const token = await start(profile);
  assert.equal((await read(token, "/context")).capabilities.cart_line_edits, true);
  const edited = coffee(2, {
    base_price_override_minor: 400, modifier_ids: ["less"],
    discount_minor: 20, note: "Patio order",
  });
  await write(token, "/sales", { lines: [{ ...edited, base_price_override_minor: -1 }] }, 400);
  await write(token, "/sales", { lines: [{ ...edited, is_free: true }] }, 400);
  const draft = await write(token, "/sales", { lines: [edited] });
  assert.equal(draft.lines[0].unit_price_minor, 395);
  assert.equal(draft.lines[0].base_price_override_minor, 400);
  assert.equal(draft.lines[0].note, "Patio order");
  assert.equal(draft.total_minor, 770);
  const free = await write(token, `/sales/${draft.id}`, {
    revision: draft.revision, lines: [{ ...edited, is_free: true, discount_minor: 0 }],
  }, 200, randomUUID(), "PATCH");
  assert.equal(free.lines[0].is_free, true);
  assert.equal(free.lines[0].modifiers.length, 1);
  assert.equal(free.total_minor, 0);
  const settled = await write(token, `/sales/${draft.id}/checkout`, {
    revision: free.revision, expected_total_minor: 0, payments: [],
  }, 200);
  assert.equal(settled.status, "paid");
  const reversed = await write(token, `/sales/${draft.id}/reverse`, { reason: "Test reversal" });
  assert.equal(reversed.lines[0].is_free, true);
  assert.equal(reversed.lines[0].base_price_override_minor, 400);
  assert.equal(reversed.lines[0].note, "Patio order");
});

test("POS profiles save multiple three-level tax rules and reject rates outside 0 to 100", async () => {
  const cambodia = {
    id: "cambodia-tax",
    tax_name: "Cambodia Tax",
    tax_mode: "exclusive",
    tax_1_name: "Special Tax",
    tax_1_rate: 7,
    calculate_tax_1_after_discount: true,
    tax_2_name: "Service Charge",
    tax_2_rate: 5,
    calculate_tax_2_after_adding_tax_1: true,
    calculate_tax_2_after_discount: true,
    tax_3_name: "VAT",
    tax_3_rate: 10,
    calculate_tax_3_after_adding_tax_1: true,
    calculate_tax_3_after_adding_tax_2: true,
    calculate_tax_3_after_discount: true,
  };
  const vatOnly = {
    ...cambodia,
    id: "vat-only",
    tax_name: "VAT Only",
    tax_mode: "inclusive",
    tax_1_name: "",
    tax_1_rate: 0,
    tax_2_name: "0",
    tax_2_rate: 0,
    calculate_tax_3_after_discount: false,
  };
  const noTax = { ...vatOnly, id: "no-tax", tax_name: "No Tax", tax_mode: "disabled", tax_3_rate: 0 };
  const rules = [cambodia, vatOnly, noTax];
  const profile = await newProfile("Three-level tax rules", {
    tax_rules: rules, default_tax_rule_id: vatOnly.id,
  });
  const token = await start(profile);
  const profilePath = "/profiles/" + profile.id;
  const context = async () => (await read(token, "/context")).profile.config;
  assert.deepEqual(profile.config.tax_rules, rules);
  assert.equal(profile.config.default_tax_rule_id, vatOnly.id);
  assert.deepEqual(profile.config.default_tax_rule, vatOnly);
  assert.deepEqual((await context()).default_tax_rule, vatOnly);
  assert.ok(!Object.hasOwn(await context(), "tax_mode"));
  assert.equal((await context()).default_tax_rule.tax_mode, "inclusive");
  assert.equal(profile.config.tax_mode, "disabled");
  assert.deepEqual((await context()).tax_rules, rules);

  const patch = (fields, expected = 200) => adminWrite(profilePath, "PATCH", {
    config: profileConfig(fields),
  }, expected);
  const reorderedRules = [noTax, cambodia, vatOnly];
  const reordered = await patch({ tax_rules: reorderedRules });
  assert.deepEqual(reordered.config.tax_rules, reorderedRules);
  assert.deepEqual((await context()).tax_rules, reorderedRules);
  assert.equal((await context()).default_tax_rule_id, vatOnly.id);
  await patch({ tax_rules: rules });
  for (const rate of ["tax_1_rate", "tax_2_rate", "tax_3_rate"]) {
    const denied = await patch({ tax_rules: [{ ...cambodia, [rate]: 100.01 }] }, 400);
    assert.match(denied.error, /must be between 0 and 100/);
  }
  await patch({ tax_rules: [{ ...cambodia, tax_1_rate: -1 }] }, 400);
  await patch({ tax_rules: [{ ...cambodia, tax_2_rate: "5" }] }, 400);
  await patch({ tax_rules: [{ ...cambodia, calculate_tax_2_after_discount: "true" }] }, 400);
  assert.deepEqual((await context()).tax_rules, rules);
  await patch({ default_tax_rule_id: "another-profile-rule" }, 400);
  await patch({ tax_rules: [{ ...cambodia, tax_mode: "invalid" }] }, 400);
  await patch({ tax_rules: [cambodia, { ...vatOnly, id: cambodia.id }] }, 400);
  await patch({ prompt_guest_cover: true });
  assert.deepEqual((await context()).tax_rules, rules);
  assert.deepEqual((await context()).default_tax_rule, vatOnly);

  const bill = await write(token, "/sales", { lines: [coffee()] });
  const changedRule = { ...cambodia, tax_name: "Cambodia updated", tax_1_rate: 7.25, tax_3_rate: 100 };
  const updatedRules = [changedRule, vatOnly];
  const updated = await patch({ tax_rules: updatedRules, default_tax_rule_id: cambodia.id });
  assert.deepEqual(updated.pending_config.tax_rules, updatedRules);
  assert.deepEqual(updated.pending_config.default_tax_rule, changedRule);
  assert.deepEqual((await context()).tax_rules, updatedRules);
  assert.deepEqual((await context()).default_tax_rule, changedRule);
  await patch({ prompt_guest_cover: true });
  await write(token, "/sales/" + bill.id + "/cancel", { revision: bill.revision, reason: "Test" }, 200);
  assert.deepEqual((await context()).tax_rules, updatedRules);
  assert.deepEqual((await context()).default_tax_rule, changedRule);
  const renamed = { ...changedRule, tax_name: "Cambodia final", tax_mode: "inclusive" };
  await patch({ tax_rules: [renamed, vatOnly] });
  assert.deepEqual((await context()).default_tax_rule, renamed);
  await patch({ tax_rules: [vatOnly] });
  assert.equal((await context()).default_tax_rule_id, null);
  assert.equal((await context()).default_tax_rule, null);
  await patch({ default_tax_rule_id: vatOnly.id });
  await patch({ default_tax_rule_id: null });
  assert.deepEqual((await context()).tax_rules, [vatOnly]);
  assert.equal((await context()).default_tax_rule, null);
  const { id, tax_mode, ...legacy } = noTax;
  const acceptedLegacy = await patch({ tax_rules: [legacy] });
  assert.match(acceptedLegacy.config.tax_rules[0].id, /^tax_/);
  assert.equal(acceptedLegacy.config.tax_rules[0].tax_mode, "disabled");
  await prepare("UPDATE pos_profiles SET config_json=json_set(config_json,'$.tax_rules',json(?)) WHERE id=?", JSON.stringify([legacy]), profile.id).run();
  const legacyRule = (await context()).tax_rules[0];
  assert.equal(legacyRule.tax_mode, "disabled");
  assert.equal((await context()).tax_rules[0].id, legacyRule.id);
  await patch({ default_tax_rule_id: legacyRule.id });
  assert.deepEqual((await context()).default_tax_rule, legacyRule);
  await patch({ tax_rules: [] });
  assert.deepEqual((await context()).tax_rules, []);

  await prepare("UPDATE pos_profiles SET config_json=json_remove(config_json,'$.tax_rules') WHERE id=?", profile.id).run();
  assert.deepEqual((await context()).tax_rules, []);
});

test("submitted orders persist on both tables and settle or cancel in place", async () => {
  const profile = await newProfile("Submitted orders", {
    working_day_enabled: false, cashier_shift_enabled: false, table_mode: "disabled",
  });
  const token = await start(profile);
  assert.equal((await read(token, "/context")).capabilities.submit_orders, true);
  const id = randomUUID();
  const path = `/sales/${id}`;
  const command = randomUUID();
  const input = { lines: [coffee(2)] };
  const submitted = await write(token, path + "/submit", input, 201, command);
  assert.equal(submitted.id, id);
  assert.equal(submitted.status, "submitted");
  assert.equal(submitted.lines[0].status, "submitted");
  assert.equal(submitted.lines[0].quantity, 2);
  assert.deepEqual(submitted.payments, []);
  assert.deepEqual(await write(token, path + "/submit", input, 201, command), submitted);
  assert.equal(await prepare("SELECT status FROM sales WHERE id=?", id).first("status"), "submitted");
  assert.equal(await prepare("SELECT status FROM sale_products WHERE sale_id=?", id).first("status"), "submitted");
  assert.equal((await read(token, "/sales?status=submitted")).sales[0].id, id);
  assert.equal((await read(token, "/sales?history=active")).sales[0].status, "submitted");

  const secondOrder = coffee(3, { line_key: "second-coffee", order_session: "second-order" });
  const expanded = await write(token, path + "/submit", { lines: [coffee(2), secondOrder] }, 200);
  assert.equal(expanded.lines[0].id, submitted.lines[0].id);
  assert.equal(expanded.lines[0].ordered_at, submitted.lines[0].ordered_at);
  assert.notEqual(expanded.lines[0].order_session, expanded.lines[1].order_session);
  const edited = await write(token, path + "/submit", { lines: [secondOrder] }, 200);
  assert.equal(edited.voided_lines[0].id, submitted.lines[0].id);
  assert.equal(edited.voided_lines[0].status, "void");
  assert.equal(edited.lines[0].id, expanded.lines[1].id);
  assert.equal(edited.lines[0].quantity, 3);
  assert.equal(edited.lines[0].status, "submitted");
  const paid = await write(token, path + "/checkout", {
    revision: edited.revision,
    expected_total_minor: edited.total_minor,
    payments: [cashPayment(edited.total_minor)],
  }, 200);
  assert.equal(paid.id, id);
  assert.equal(paid.status, "paid");
  assert.equal(paid.lines[0].status, "paid");
  assert.equal(paid.voided_lines[0].status, "void");

  const discardedPath = `/sales/${randomUUID()}`;
  const discarded = await write(token, discardedPath + "/submit", {
    ...input,
    expected_context: { business_date: "2026-01-14", working_day_id: null, shift_id: null },
  });
  assert.equal(discarded.business_date, "2026-01-14");
  const cancelled = await write(token, discardedPath + "/cancel", {
    revision: discarded.revision, reason: "Customer cancelled",
  }, 200);
  assert.equal(cancelled.status, "cancelled");
  assert.equal(cancelled.lines[0].status, "cancelled");
});

test("shift close requires review of current pending bills and carryovers", async () => {
  const branch="pending-bill-review-branch";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Pending bill review')",branch,branch).run();
  const profile=await newProfile("Pending bill review",{table_mode:"disabled",cashier_shift_enabled:true},branch);
  const token=await start(profile);
  const shift=await write(token,"/cashier-shifts",{});
  const first=await write(token,"/sales",{lines:[coffee()]});
  const preview=await reconciliation(token,shift);
  assert.deepEqual(preview.pending_bill_ids,[first.id]);
  const input={activity_revision:preview.activity_revision,counts:preview.counts.map(row=>({
    payment_type_id:row.payment_type_id,currency:row.currency,declared_minor:row.expected_minor,
  }))};
  const close=body=>write(token,`/cashier-shifts/${shift.id}/close`,body,409);
  assert.equal((await close(input)).code,"SHIFT_PENDING_BILLS_CHANGED");
  const second=await write(token,"/sales",{lines:[coffee(2)]});
  const changed=await reconciliation(token,shift);
  assert.deepEqual(changed.pending_bill_ids.toSorted(),[first.id,second.id].toSorted());
  assert.equal((await close({...input,activity_revision:changed.activity_revision,
    acknowledged_pending_bill_ids:preview.pending_bill_ids})).code,"SHIFT_PENDING_BILLS_CHANGED");
  assert.equal((await read(token,`/cashier-shifts/${shift.id}`)).closed_at,null);
  await closeShift(token,shift,changed);
  assert.equal((await read(token,`/sales/${first.id}`)).status,"open");
  assert.equal((await read(token,`/sales/${second.id}`)).status,"open");

  const next=await write(token,"/cashier-shifts",{});
  const carryovers=await reconciliation(token,next);
  assert.deepEqual(carryovers.pending_bill_ids.toSorted(),[first.id,second.id].toSorted());
  assert.equal((await write(token,`/cashier-shifts/${next.id}/close`,{
    activity_revision:carryovers.activity_revision,counts:input.counts,
    acknowledged_pending_bill_ids:[],
  },409)).code,"SHIFT_PENDING_BILLS_CHANGED");
  for(const bill of [first,second])
    await write(token,`/sales/${bill.id}/cancel`,{revision:bill.revision,reason:"Reviewed carryover"},200);
  const cleared=await reconciliation(token,next);
  assert.deepEqual(cleared.pending_bill_ids,[]);
  await closeShift(token,next,cleared);
});

test("active sales history pages current shift activity and carries open bills forward", async () => {
  const profile = await newProfile("Sales history", {
    working_day_enabled: false,
    cashier_shift_enabled: true,
    table_mode: "disabled",
  });
  const token = await start(profile);
  const history = (query = "") => read(token, "/sales?history=active" + query);
  assert.equal((await history()).history_scope, null);
  await read(token, "/sales?history=active&status=open", 400);

  const first = await write(token, "/cashier-shifts", {});
  const paidDraft = await write(token, "/sales", { lines: [coffee(2)] });
  await write(token, `/sales/${paidDraft.id}/checkout`, {
    revision: paidDraft.revision,
    expected_total_minor: paidDraft.total_minor,
    payments: [cashPayment(paidDraft.total_minor)],
  }, 200);
  const carryover = await write(token, "/sales", { lines: [coffee(3)] });
  const previousVoid = await write(token, "/sales", { lines: [coffee()] });
  await write(token, `/sales/${previousVoid.id}/cancel`,
    { revision: previousVoid.revision, reason: "First shift" }, 200);
  assert.equal((await history()).sales.length, 3);
  await closeShift(token, first, await reconciliation(token, first));
  assert.deepEqual((await history()).sales, []);
  const archived = await history(`&history_shift=${first.id}`);
  assert.deepEqual(archived.history_scope, { profile_id: profile.id, kind: "archive", id: profile.id });
  assert.deepEqual(archived.history_filters, { history_shift: first.id });
  assert.deepEqual(archived.sales.map(row => row.id), [paidDraft.id]);
  const paid = await read(token, `/sales/${paidDraft.id}`);
  assert.equal(paid.status, "paid");
  assert.equal(paid.lines[0].quantity, 2);
  const dates = `&history_from=${paid.business_date}&history_to=${paid.business_date}`;
  const recent = await history(dates + "&page_size=1&overview=1");
  assert.deepEqual(
    recent.history_overview.map(row => row.id).sort(),
    [paidDraft.id, previousVoid.id].sort(),
  );
  const batch = await history(dates + `&history_ids=${paid.id}`);
  assert.deepEqual(batch.sales.map(row => row.id), [paidDraft.id]);
  assert.deepEqual((await history("&history_shift=another-profile")).sales, []);

  const second = await write(token, "/cashier-shifts", {});
  const discarded = await write(token, "/sales", { lines: [coffee()] });
  await write(token, `/sales/${discarded.id}/cancel`,
    { revision: discarded.revision, reason: "Second shift" }, 200);
  const firstPage = await history("&page_size=1");
  const lastPage = await history("&page_size=1&page=2");
  assert.equal(firstPage.history_scope.id, second.id);
  assert.equal(firstPage.history_scope.profile_id, profile.id);
  assert.equal(firstPage.has_more, true);
  assert.equal(lastPage.has_more, false);
  const rows = [...firstPage.sales, ...lastPage.sales];
  assert.deepEqual(
    rows.map(({ id, status, item_quantity }) => [id, status, item_quantity]),
    [[discarded.id, "cancelled", 1], [carryover.id, "open", 3]],
  );
  const readHistory = async () => {
    const res = await request(prefix + "/sales?history=active", token, "GET", undefined, undefined,
      { "x-test-d1-reads": "1" });
    assert.equal(res.status, 200);
    assert.equal((await res.json()).sales.length, 2);
    return Number(res.headers.get("x-test-rows-read"));
  };
  const beforeArchive = await readHistory();
  const fields = "business_id,branch_id,profile_id,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_by,updated_by,status";
  try {
    await prepare(`WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i<500)
      INSERT INTO sales(id,business_date,created_at,updated_at,${fields})
      SELECT 'archived_history_'||i,'2001-01-01','2001-01-01T00:00:00Z','2001-01-01T00:00:00Z',${fields}
      FROM sales CROSS JOIN n WHERE id=?`, previousVoid.id).run();
    const afterArchive = await readHistory();
    assert.ok(beforeArchive > 0 && afterArchive <= beforeArchive + 5, `${beforeArchive} -> ${afterArchive}`);
    console.info(`active shift history: ${beforeArchive} rows before adding 500 archived bills, ${afterArchive} afterwards`);
  } finally {
    await prepare("DELETE FROM sales WHERE profile_id=? AND id GLOB 'archived_history_*'", profile.id).run();
  }
  assert.equal((await read(token, `/sales?shift_id=${first.id}`)).sales[0].id, paidDraft.id);
  await closeShift(token, second, await reconciliation(token, second));
});

test("shift-only, day-only and independent profiles, menu descendants and inclusive rounding", async () => {
  for (const [dayEnabled, shiftEnabled] of [
    [false, false],
    [false, true],
    [true, false],
  ]) {
    const profile = await newProfile(`Flags ${dayEnabled} ${shiftEnabled}`, {
      working_day_enabled: dayEnabled,
      cashier_shift_enabled: shiftEnabled,
      table_mode: "disabled",
      catalog_mode: "menu",
      selected_ids: ["main-menu"],
      tax_mode: "inclusive",
      tax_rate_bps: 1000,
    });
    const token = await start(profile);
    assert.deepEqual((await read(token, "/context")).profile.config.legacy_tax, {
      tax_mode: "inclusive", tax_rate_bps: 1000,
    });
    assert.deepEqual(
      (await read(token, "/catalog")).products.map((row) => row.id),
      ["coffee"],
    );
    assert.deepEqual((await read(token, "/tables")).tables, []);
    const day = dayEnabled ? await write(token, "/working-days", {}) : null;
    if (!dayEnabled) await write(token, "/working-days", {}, 409);
    const shift = shiftEnabled
      ? await write(token, "/cashier-shifts", {})
      : null;
    if (!shiftEnabled) await write(token, "/cashier-shifts", {}, 409);
    await write(
      token,
      "/sales",
      { table_id: "table-a", lines: [coffee()] },
      400,
    );
    const sale = await write(token, "/sales", {
      lines: [coffee(1, { modifier_ids: ["less"] })],
    });
    assert.equal(sale.total_minor, 246);
    assert.equal(sale.tax_minor, 22);
    const updated = await write(
      token,
      `/sales/${sale.id}`,
      { revision: 1, note: "Counter order" },
      200,
      randomUUID(),
      "PATCH",
    );
    assert.equal(updated.revision, 2);
    await write(
      token,
      `/sales/${sale.id}`,
      { revision: 1, note: "Stale edit" },
      409,
      randomUUID(),
      "PATCH",
    );
    const paid = await write(
      token,
      `/sales/${sale.id}/checkout`,
      {
        revision: 2,
        expected_total_minor: 246,
        payments: [cashPayment(9820, "KHR")],
      },
      200,
    );
    assert.equal(paid.shift_id, shift?.id ?? null);
    assert.equal(paid.working_day_id, day?.id ?? null);
    const history = await read(token, "/sales?history=active");
    assert.equal(history.history_scope.kind, shift ? "shift" : day ? "working_day" : "business_date");
    assert.equal(history.sales[0].id, paid.id);
    if (shift)
      await closeShift(token, shift, await reconciliation(token, shift));
    if (day) await write(token, `/working-days/${day.id}/close`, {}, 200);
  }
});

test("receipt cashier records the closing operator independently of the bill creator", async () => {
  const profile = await newProfile("Receipt attribution", {working_day_enabled:false, cashier_shift_enabled:false});
  const opener = await start(profile);
  await account("receipt-closer", "cafe", "manager");
  await prepare("UPDATE users SET display_name='Sokha' WHERE id='receipt-closer'").run();
  const closer = await start(profile, await login("receipt-closer"));
  const bill = await write(opener, "/sales", {lines:[coffee()]});
  assert.equal(bill.created_by_name, "owner");
  assert.equal(bill.closed_by_name, null);
  const checkout = {revision:bill.revision, expected_total_minor:bill.total_minor,
    payments:[cashPayment(bill.total_minor)], closed_by_name:"Untrusted name"};
  const key = randomUUID();
  const paid = await write(closer, `/sales/${bill.id}/checkout`, checkout, 200, key);
  assert.equal(paid.settled_by, "receipt-closer");
  assert.equal(paid.closed_by_name, "Sokha");
  assert.equal(paid.created_by_name, "owner");
  await prepare("UPDATE users SET display_name='Renamed' WHERE id='receipt-closer'").run();
  assert.deepEqual(await write(closer, `/sales/${bill.id}/checkout`, checkout, 200, key), paid);
  assert.equal((await read(opener, `/sales/${bill.id}`)).closed_by_name, "Sokha");
  assert.equal((await read(opener, "/sales?status=paid")).sales[0].closed_by_name, "Sokha");
});

test("settlement rollback, concurrent idempotent retry, and close versus checkout", async () => {
  const profile = await newProfile("Concurrency", {
    cashier_shift_enabled: true,
  });
  const token = await start(profile);
  const shift = await write(token, "/cashier-shifts", {});
  const sale = await write(token, "/sales", { lines: [coffee()] });
  const body = {
    revision: 1,
    expected_total_minor: 251,
    payments: [cashPayment(251)],
  };
  await db
    .prepare(
      `CREATE TRIGGER fail_fixture_payment BEFORE INSERT ON sale_payments
    WHEN NEW.sale_id='${sale.id}' BEGIN SELECT RAISE(ABORT,'simulated_payment_failure'); END;`,
    )
    .run();
  const key = randomUUID();
  await write(token, `/sales/${sale.id}/checkout`, body, 500, key);
  assert.equal((await read(token, `/sales/${sale.id}`)).status, "open");
  assert.equal(
    await prepare(
      "SELECT count(*) AS n FROM sale_payments WHERE sale_id=?",
      sale.id,
    ).first("n"),
    0,
  );
  assert.equal(
    await prepare(
      "SELECT count(*) AS n FROM pos_commands WHERE idempotency_key=?",
      key,
    ).first("n"),
    0,
  );
  await db.prepare("DROP TRIGGER fail_fixture_payment").run();
  const identical = await Promise.all(
    Array.from({ length: 3 }, () =>
      write(token, `/sales/${sale.id}/checkout`, body, 200, key),
    ),
  );
  assert.deepEqual(identical[0], identical[2]);
  assert.equal(
    await prepare(
      "SELECT count(*) AS n FROM sale_payments WHERE sale_id=?",
      sale.id,
    ).first("n"),
    1,
  );

  const next = await write(token, "/sales", { lines: [coffee()] });
  const preview = await reconciliation(token, shift);
  const countInput = {
    activity_revision: preview.activity_revision,
    acknowledged_pending_bill_ids: preview.pending_bill_ids,
    counts: preview.counts.map((row) => ({
      payment_type_id: row.payment_type_id,
      currency: row.currency,
      declared_minor: row.expected_minor,
    })),
  };
  const outcomes = await Promise.all([
    request(
      prefix + `/sales/${next.id}/checkout`,
      token,
      "POST",
      body,
      randomUUID(),
    ),
    request(
      prefix + `/cashier-shifts/${shift.id}/close`,
      token,
      "POST",
      countInput,
      randomUUID(),
    ),
  ]);
  assert.deepEqual(outcomes.map((result) => result.status).sort(), [200, 409]);
  if (outcomes[0].status === 200)
    await closeShift(token, shift, await reconciliation(token, shift));
  else
    await write(
      token,
      `/sales/${next.id}/cancel`,
      { revision: 1, reason: "Test close" },
      200,
    );
});

test("queued checkout keeps its original shift and replays after the shift closes", async () => {
  const profile = await newProfile("Guarded checkout", {
    cashier_shift_enabled: true,
  });
  const token = await start(profile);
  const initial = await write(token, "/cashier-shifts", {});
  const context = await read(token, "/context");
  assert.equal(context.capabilities.sale_context_guard, true);
  const expected = {
    business_date: context.local_date,
    working_day_id: null,
    shift_id: initial.id,
  };
  const draft = await write(token, "/sales", {
    lines: [{ product_id: "coffee", quantity: 1 }],
    expected_context: expected,
  });
  const body = {
    revision: draft.revision,
    expected_total_minor: draft.total_minor,
    expected_context: expected,
    payments: [
      {
        payment_type_id: cash,
        currency: "USD",
        amount_minor: draft.total_minor,
      },
    ],
  };
  const key = randomUUID();
  const first = await write(
    token,
    `/sales/${draft.id}/checkout`,
    body,
    200,
    key,
  );
  await closeShift(token, initial, await reconciliation(token, initial));
  const next = await write(token, "/cashier-shifts", {});
  const replay = await write(
    token,
    `/sales/${draft.id}/checkout`,
    body,
    200,
    key,
  );
  assert.equal(replay.id, first.id);
  assert.equal(replay.shift_id, initial.id);
  const stale = await write(
    token,
    "/sales",
    {
      lines: [{ product_id: "coffee", quantity: 1 }],
      expected_context: expected,
    },
    409,
  );
  assert.equal(stale.code, "SALE_CONTEXT_CHANGED");
  const second = await write(token, "/sales", {
    lines: [{ product_id: "coffee", quantity: 1 }],
  });
  const mismatch = await write(
    token,
    `/sales/${second.id}/checkout`,
    {
      ...body,
      revision: second.revision,
    },
    409,
  );
  assert.equal(mismatch.code, "SALE_CONTEXT_CHANGED");
  assert.equal((await read(token, `/sales/${second.id}`)).status, "open");
  await closeShift(token, next, await reconciliation(token, next));
});

test("device sessions renew after password-token expiry and respect live access", async () => {
  const profile = await newProfile("Device sessions");
  const different = await newProfile("Separate device sessions");
  const ownerToken = await start(profile);
  const otherProfileToken = await start(different);
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: ["cashier"] }, 200);
  const cashier = await start(profile, await login("cashier"));
  const { privateKey, publicKey } = generateKeyPairSync("ed25519");
  const descriptor = {
    device_id: randomUUID(),
    device_name: "Counter",
    public_key: Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("hex"),
  };
  const enrolled = await write(cashier, "/devices", descriptor);
  const second = await write(cashier, "/devices", descriptor);
  assert.equal(second.id, enrolled.id);
  await write(cashier, "/devices", { ...descriptor, public_key: "00".repeat(32) }, 409);
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: ["cashier"] }, 200);
  assert.equal((await read(ownerToken, "/devices")).devices[0].revoked_at, null);
  assert.equal((await read(otherProfileToken, "/devices")).devices.length, 0);
  await write(otherProfileToken, `/devices/${enrolled.id}`, undefined, 404, randomUUID(), "DELETE");

  await prepare("UPDATE pos_sessions SET expires_at=0 WHERE user_id='cashier' AND profile_id=?", profile.id).run();
  await read(cashier, "/context", 401);
  const proof = (issuedAt = Math.floor(Date.now() / 1000)) => {
    const nonce = randomBytes(32).toString("hex");
    const message = `emenu.pos.device-session.v1\n${enrolled.id}\n${issuedAt}\n${nonce}`;
    return {
      credential_id: enrolled.id, issued_at: issuedAt, nonce,
      signature: sign(null, Buffer.from(message), privateKey).toString("hex"),
    };
  };
  const renew = (body) => request(prefix + "/auth/device-session", null, "POST", body);
  const expired = await renew(proof(1));
  assert.equal(expired.status, 409);
  const forged = await renew({ ...proof(), signature: "00".repeat(64) });
  assert.equal(forged.status, 401);
  const input = proof();
  const competing = await Promise.all([renew(input), renew(input)]);
  assert.deepEqual(competing.map((response) => response.status).sort(), [201, 401]);
  const { token } = await competing.find((response) => response.status === 201).json();
  const view = await read(token, "/context");
  assert.equal(view.operator.id, "cashier");
  assert.equal(view.profile.id, profile.id);
  assert.equal(view.capabilities.device_sessions, true);
  assert.equal((await write(token, "/devices", descriptor, 403)).code, "PASSWORD_SESSION_REQUIRED");
  const sale = await write(token, "/sales", { lines: [coffee()] });
  assert.equal(sale.status, "open");

  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: [] }, 200);
  assert.equal((await renew(proof())).status, 401);
  await read(token, "/context", 401);
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: ["cashier"] }, 200);
  assert.equal((await renew(proof())).status, 401);
  const reauthenticated = await start(profile, await login("cashier"));
  assert.equal((await write(reauthenticated, "/devices", descriptor)).id, enrolled.id);
  await read(token, "/context", 401);
  assert.equal((await renew(proof())).status, 201);
  await write(ownerToken, `/devices/${enrolled.id}`, undefined, 200, randomUUID(), "DELETE");
  assert.equal((await renew(proof())).status, 401);
  await read(reauthenticated, "/context", 401);
});

test("a designated device owns a branch and advances its operating journal exactly once", async () => {
  const branch = "store-authority-branch";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Authority branch')", branch, branch).run();
  const profile = await newProfile("Store authority", { working_day_enabled: true }, branch);
  const peerProfile = await newProfile("Store authority peer", {}, branch);
  const other = await newProfile("Store authority other branch");
  async function device(selected) {
    const token = await start(selected);
    const key = generateKeyPairSync("ed25519").publicKey.export({ format: "jwk" }).x;
    await write(token, "/devices", {
      device_id: randomUUID(),
      device_name: "Designated register",
      public_key: Buffer.from(key, "base64url").toString("hex"),
    });
    return token;
  }
  const host = await device(profile);
  const peer = await device(peerProfile);
  const unrelated = await start(other);
  const oldDay = await write(host, "/working-days", {});
  assert.equal((await write(host, "/store-authority", {}, 409)).code, "STORE_BRANCH_BUSY");
  await write(host, `/working-days/${oldDay.id}/close`, {}, 200);

  const { epoch } = await write(host, "/store-authority", {});
  await write(host, "/staff/username-manager/username", { username: "store-manager" }, 200, randomUUID(), "PUT");
  assert.equal((await write(host, "/store-authority", {}, 200)).epoch, epoch);
  assert.equal((await read(peer, "/store-authority")).authority.owned_by_device, false);
  assert.equal((await read(unrelated, "/store-authority")).authority, null);
  assert.equal((await write(peer, "/store-authority", {}, 409)).code, "STORE_REGISTER_REQUIRED");
  assert.equal((await write(peer, "/sales", { lines: [coffee()] }, 409)).code, "STORE_REGISTER_REQUIRED");
  const openedAt = "2026-01-14T16:52:00.000Z";
  const event = {
    epoch, sequence: 1, kind: "open_day", resource_id: randomUUID(),
    occurred_at: openedAt,
    settings: { working_day_enabled: true, cashier_shift_enabled: false },
    payload: {},
  };
  const command = randomUUID();
  assert.equal((await write(host, "/store-operations", { ...event, profile_id: peerProfile.id }, 403)).code, "WRONG_REGISTER_SESSION");
  assert.equal((await write(host, "/store-operations", { ...event, sequence: 2 }, 409)).code, "STORE_SEQUENCE_CHANGED");
  assert.equal((await write(peer, "/store-operations", event, 409)).code, "STORE_REGISTER_REQUIRED");
  const opened = await write(host, "/store-operations", event, 201, command);
  assert.equal(opened.id, event.resource_id);
  assert.equal(opened.opened_at, openedAt);
  assert.equal(opened.business_date, "2026-01-14");
  assert.deepEqual(await write(host, "/store-operations", event, 201, command), opened);
  assert.equal((await write(host, "/store-operations", { ...event, occurred_at: "2026-01-14T16:50:00.000Z" }, 409, command)).code, "IDEMPOTENCY_CONFLICT");
  assert.equal((await read(host, "/store-authority")).authority.last_sequence, 1);
  await write(host, "/store-authority", { epoch, last_sequence: 1 }, 409, randomUUID(), "DELETE");
  const saleId = randomUUID();
  const checkout = {
    ...event, sequence: 2, kind: "checkout", resource_id: saleId,
    occurred_at: "2026-01-14T17:20:00.000Z",
    payload: {
      currency: "USD", exchange_rate: "4000", tax_mode: "exclusive", tax_rate_bps: 0,
      tax_rule: compoundTax,
      table_mode: "optional", customer_id: "walkin_cafe", customer_name: "Walk-in",
      expected_context: { business_date: opened.business_date, working_day_id: opened.id, shift_id: null },
      lines: [{
        product_id: "coffee", product_name: "Coffee", price_list_id: "",
        quantity: 4, unit_price_minor: 251, base_price_override_minor: 251,
        note: "Offline line note", ...discountedLine,
      }],
      total_minor: discountedLine.total_minor,
      payment_types: (await read(host, "/context")).payment_types,
      payments: [cashPayment(discountedLine.total_minor)],
      receipt: { business_name: "Cafe", template: { show_tax: false }, copies: 1 },
    },
  };
  const saleKey = randomUUID();
  await db.batch([
    prepare(`INSERT INTO subscription_plans(id,code,name,pos_enabled,max_daily_pos_sales)
      VALUES ('pos-store-test','pos-store-test','POS store test',1,0)`),
    prepare("INSERT INTO business_subscriptions(id,business_id,plan_id) VALUES ('pos-store-test','cafe','pos-store-test')"),
  ]);
  try {
    assert.equal(
      (await write(host, "/store-operations", checkout, 409, saleKey)).code,
      "PLAN_DAILY_POS_SALE_LIMIT",
    );
    await read(host, `/sales/${saleId}`, 404);
    assert.equal((await read(host, "/store-authority")).authority.last_sequence, 1);
  } finally {
    await db.batch([
      prepare("DELETE FROM business_subscriptions WHERE id='pos-store-test'"),
      prepare("DELETE FROM subscription_plans WHERE id='pos-store-test'"),
    ]);
  }
  await prepare(`CREATE TRIGGER store_import_fails BEFORE INSERT ON sale_payments
    WHEN NEW.sale_id='${saleId}' BEGIN SELECT RAISE(ABORT,'simulated_store_payment_failure'); END`).run();
  try {
    await write(host, "/store-operations", checkout, 500, saleKey);
    await read(host, `/sales/${saleId}`, 404);
    assert.equal((await read(host, "/store-authority")).authority.last_sequence, 1);
  } finally {
    await prepare("DROP TRIGGER store_import_fails").run();
  }
  const saved = await Promise.all([
    write(host, "/store-operations", checkout, 201, saleKey),
    write(host, "/store-operations", checkout, 201, saleKey),
  ]);
  assert.deepEqual(saved[0], saved[1]);
  assert.equal(saved[0].payments.length, 1);
  assert.equal(saved[0].lines[0].base_price_override_minor, 251);
  assert.equal(saved[0].lines[0].note, "Offline line note");
  assert.deepEqual(saved[0].tax_rule, compoundTax);
  for (const [field, amount] of Object.entries(discountedLine)) {
    assert.equal(saved[0][field], amount);
    assert.equal(saved[0].lines[0][field], amount);
  }
  assert.equal((await read(host, "/store-authority")).authority.last_sequence, 2);
  const refund = {
    ...event,
    sequence: 3,
    kind: "reversal",
    resource_id: randomUUID(),
    occurred_at: "2026-01-14T17:22:00.000Z",
    payload: {
      original_sale_id: saleId,
      reason: "Returned",
      expected_context: checkout.payload.expected_context,
    },
  };
  await write(host, "/store-operations", refund, 400);
  assert.equal((await write(host, "/store-operations", {
    ...refund,
    payload: { ...refund.payload, expected_total_minor: 250 },
  }, 409)).code, "BILL_CHANGED");
  assert.equal((await read(host, "/store-authority")).authority.last_sequence, 2);
  await read(host, `/sales/${refund.resource_id}`, 404);
  await write(host, "/store-operations", {
    ...event, sequence: 3, kind: "close_day", occurred_at: "2026-01-14T17:25:00.000Z",
  }, 200);
  await write(host, "/store-authority", { epoch, last_sequence: 3 }, 200, randomUUID(), "DELETE");
  assert.equal((await read(peer, "/store-authority")).authority, null);
  const replacement = await write(peer, "/store-authority", {});
  await write(host, "/store-authority", { epoch, last_sequence: 3 }, 200, randomUUID(), "DELETE");
  assert.equal((await read(peer, "/store-authority")).authority.epoch, replacement.epoch);
  await write(peer, "/store-authority", { epoch: replacement.epoch, last_sequence: 0 }, 200, randomUUID(), "DELETE");
  const afterHandoff = await write(host, "/working-days", {});
  await write(host, `/working-days/${afterHandoff.id}/close`, {}, 200);
});

test("the designated owner recovers a removed operator's queued entries without changing attribution", async () => {
  const branch = "recovery-branch";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Recovery branch')", branch, branch).run();
  await account("recovery-cashier", "cafe", "editor");
  const primary = await newProfile("Recovery primary", {}, branch);
  const target = await newProfile("Recovery secondary", {}, branch);
  const foreign = await newProfile("Recovery other branch");
  await adminWrite(`/profiles/${target.id}/grants`, "PUT", { user_ids: ["recovery-cashier"] }, 200);
  const owner = await start(primary);
  const cashier = await start(target, await login("recovery-cashier"));
  const manager = await start(target, await login("username-manager"));
  const other = await start(foreign);
  const sameIdWrongKey = await start(target);
  const descriptor = {
    device_id: randomUUID(), device_name: "Recovery register",
    public_key: randomBytes(32).toString("hex"),
  };
  for (const token of [owner, cashier, manager, other]) await write(token, "/devices", descriptor);
  await write(sameIdWrongKey, "/devices", { ...descriptor, public_key: randomBytes(32).toString("hex") });
  const { epoch } = await write(owner, "/store-authority", {});
  assert.equal((await read(sameIdWrongKey, "/store-authority")).authority.owned_by_device, false);

  const operation = (sequence, profile = target) => ({
    epoch, sequence, profile_id: profile.id, kind: "checkout", resource_id: randomUUID(),
    occurred_at: "2026-01-14T16:30:00.000Z",
    settings: { working_day_enabled: false, cashier_shift_enabled: false },
    payload: {
      currency: "USD", exchange_rate: "4000", tax_mode: "disabled", tax_rate_bps: 0,
      table_mode: "optional", customer_id: "walkin_cafe", customer_name: "Walk-in",
      expected_context: { business_date: "2026-01-14", working_day_id: null, shift_id: null },
      lines: [{ product_id: "coffee", product_name: "Coffee", price_list_id: "", quantity: 1,
        unit_price_minor: 251, subtotal_minor: 251, tax_minor: 0, total_minor: 251 }],
      total_minor: 251, payments: [cashPayment(251)],
      receipt: { business_name: "Cafe", template: { show_tax: false }, copies: 1, operator_name: "Original cashier" },
    },
  });
  const paymentTypes = (await read(cashier, "/context")).payment_types;
  const first = operation(1);
  first.payload.payment_types = paymentTypes;
  const second = operation(2);
  second.payload.payment_types = paymentTypes;
  const third = operation(3, primary);
  third.payload.payment_types = paymentTypes;
  const firstKey = randomUUID();
  const secondKey = randomUUID();
  const recover = (token, event, key, expected = 201, overrides = {}) => write(token, "/store-operations/recover", {
    profile_id: target.id, operator_id: "recovery-cashier", operation: event,
    reason: "Cashier left after the sale", ...overrides,
  }, expected, key);

  const committed = await write(cashier, "/store-operations", first, 201, firstKey);
  assert.deepEqual(await recover(owner, first, firstKey), committed);
  assert.deepEqual((await read(owner, "/store-operations/recoveries")).recoveries, []);
  assert.equal((await recover(owner, second, secondKey, 409)).code, "STORE_OPERATOR_ACTIVE");
  assert.equal((await recover(manager, second, secondKey, 403)).code, "STORE_OWNER_REQUIRED");
  assert.equal((await recover(sameIdWrongKey, second, secondKey, 409)).code, "STORE_REGISTER_REQUIRED");
  assert.equal((await recover(other, second, secondKey, 403)).code, "WRONG_REGISTER_SESSION");
  await read(cashier, "/store-operations/recoveries", 403);
  assert.equal((await recover(owner, second, secondKey, 409, { operator_id: "username-ungranted" })).code, "STORE_OPERATOR_UNKNOWN");

  await prepare("DELETE FROM memberships WHERE user_id='recovery-cashier' AND business_id='cafe'").run();
  await write(cashier, "/store-operations", second, 401, secondKey);
  await prepare(`CREATE TRIGGER recovery_import_fails BEFORE INSERT ON sale_payments
    WHEN NEW.sale_id='${second.resource_id}' BEGIN SELECT RAISE(ABORT,'simulated_recovery_failure'); END`).run();
  try {
    await recover(owner, second, secondKey, 500);
    assert.equal((await read(owner, "/store-authority")).authority.last_sequence, 1);
    assert.deepEqual((await read(owner, "/store-operations/recoveries")).recoveries, []);
  } finally {
    await prepare("DROP TRIGGER recovery_import_fails").run();
  }
  const copies = await Promise.all([recover(owner, second, secondKey), recover(owner, second, secondKey)]);
  assert.deepEqual(copies[0], copies[1]);
  assert.equal(copies[0].settled_by, "recovery-cashier");
  assert.equal(copies[0].closed_by_name, "recovery-cashier");
  assert.equal(copies[0].profile_id, target.id);
  assert.equal(copies[0].payments.length, 1);
  const changed = { ...second, occurred_at: "2026-01-14T16:35:00.000Z" };
  assert.equal((await recover(owner, changed, secondKey, 409)).code, "IDEMPOTENCY_CONFLICT");
  const { recoveries: [audit] } = await read(manager, "/store-operations/recoveries");
  assert.deepEqual({ ...audit, approved_at: undefined }, {
    epoch, sequence: 2, profile_id: target.id, command_id: secondKey, operator_id: "recovery-cashier",
    approved_by: "owner", reason: "Cashier left after the sale", approved_at: undefined,
  });
  assert.ok(Date.parse(audit.approved_at) > Date.parse(second.occurred_at));
  assert.equal((await read(owner, "/store-operations/recoveries")).recoveries.length, 1);
  assert.deepEqual((await read(other, "/store-operations/recoveries")).recoveries, []);
  await write(owner, "/store-operations", third);
  await write(owner, "/store-authority", { epoch, last_sequence: 3 }, 200, randomUUID(), "DELETE");
  assert.equal((await read(owner, "/store-operations/recoveries")).recoveries.length, 1);
});

test(
  "paired Dart tills share a branch day, settle independently by profile, and replay offline operations",
  {
    skip: !process.env.POS_DART_EXECUTABLE,
  },
  async () => {
    const branch = "offline-smoke-branch";
    await db.batch([
      prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Offline store')", branch, branch),
      prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES ('offline-floor','cafe',?,'Floor')", branch),
      prepare(`INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token)
        VALUES ('offline-table','cafe',?,'offline-floor','1','Table 1','offline-table-token')`, branch),
    ]);
    // Continuous fixture series keep historical offline timestamps valid at month boundaries.
    const smokeSeries = {};
    for (const [kind, table] of [["working_day", "working_days"], ["cashier_shift", "cashier_shifts"], ["sale", "sales"]]) {
      const series = await adminWrite("/document-series", "POST", {
        name: "Offline smoke " + kind, table_name: table,
        template: "SMOKE-" + kind.toUpperCase() + "-", reset: "continues", digits: 6,
      }, 201);
      smokeSeries[kind + "_series_id"] = series.id;
    }
    const profile = await newProfile("Dart register", {
      ...smokeSeries,
      table_mode: "required",
      working_day_enabled: true,
      cashier_shift_enabled: true,
    }, branch);
    const second = await newProfile("Dart retail", {
      ...smokeSeries,
      table_mode: "disabled", working_day_enabled: true, cashier_shift_enabled: true,
    }, branch);
    const token = await start(profile);
    const secondToken = await start(second);
    const address = await runtime.ready;
    // Change the catalog after the tills have captured the receipt offline.
    await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: ["cashier"] }, 200);
    await write(token, "/staff/cashier/username", { username: "counter-cashier" }, 200, randomUUID(), "PUT");
    await prepare(`CREATE TRIGGER store_smoke_reprice AFTER INSERT ON cashier_shifts
      WHEN NEW.profile_id='${profile.id}'
      BEGIN UPDATE products SET price_cents=9.99 WHERE id='coffee'; END`).run();
    let result;
    try {
      const { stdout } = await exec(
        process.env.POS_DART_EXECUTABLE,
        [
          process.env.POS_FLUTTER_TOOL_SNAPSHOT ?? resolve(process.env.POS_DART_EXECUTABLE, "../../../flutter_tools.snapshot"),
          "test", "--no-pub", "--reporter=expanded", "tool/worker_sync_smoke_test.dart",
        ],
        {
          cwd: resolve(root, "apps/pos"),
          env: {
            ...process.env,
            POS_API_BASE: address.href,
            POS_BUSINESS_SLUG: "cafe",
            POS_EMAIL: emailFor("owner"),
            POS_CASHIER_USERNAME: "counter-cashier",
            POS_PASSWORD: "fixture-password",
            POS_PROFILE_ID: profile.id,
            POS_SECOND_PROFILE_ID: second.id,
            POS_SMOKE_REVOKE_CASHIER_TOKEN: admin,
            POS_PRODUCT_ID: "coffee",
          },
          timeout: 120_000,
          maxBuffer: 4 * 1024 * 1024,
        },
      );
      const output = stdout.split(/\r?\n/).find(line => line.includes("POS_SMOKE_RESULT "));
      assert.ok(output, "Flutter smoke test did not report its result");
      result = JSON.parse(output.slice(output.indexOf("POS_SMOKE_RESULT ") + "POS_SMOKE_RESULT ".length));
      assert.equal(await prepare("SELECT price_cents FROM products WHERE id='coffee'").first("price_cents"), 9.99);
    } finally {
      await db.batch([
        prepare("DROP TRIGGER store_smoke_reprice"),
        prepare("UPDATE products SET price_cents=2.51 WHERE id='coffee'"),
      ]);
    }
    const sales = await read(token, "/sales?status=paid");
    assert.equal(sales.sales.length, 2);
    assert.equal(sales.sales.find(row => row.id === result.server_sale_id).total_minor, result.amount_minor);
    const receipt = await read(token, `/sales/${result.server_sale_id}`);
    assert.equal(receipt.guest_cover, 4);
    assert.equal(receipt.business_date, result.business_date);
    assert.equal(receipt.settled_at, result.checkout_at);
    assert.equal(receipt.shift_id, result.last_shift_id);
    assert.equal(receipt.settled_by, "cashier");
    assert.equal(receipt.lines[0].unit_price_minor, 251);
    assert.equal(receipt.lines[0].base_price_override_minor, 251);
    assert.equal(receipt.lines[0].note, "Offline table order");
    assert.deepEqual(receipt.payments.map((entry) => entry.currency), ["USD", "KHR", "KHR"]);
    assert.equal(receipt.reversed_by_sale_id, result.reversal_id);
    const reversal = await read(token, `/sales/${result.reversal_id}`);
    assert.equal(reversal.reverses_sale_id, result.server_sale_id);
    assert.equal(reversal.guest_cover, 4);
    assert.equal(reversal.working_day_id, result.reversal_day_id);
    assert.equal(reversal.shift_id, result.reversal_shift_id);
    assert.equal(reversal.settled_by, "owner");
    assert.equal(reversal.total_minor, -251);
    assert.deepEqual(reversal.payments.map(row => row.amount_minor), [-125, -6000, 960]);
    assert.deepEqual(reversal.payments.map(row => row.reverses_payment_id), receipt.payments.map(row => row.id));
    assert.equal(result.reversal_shift_id, result.last_shift_id);
    assert.equal(result.reversal_day_id, result.day_id);
    const first = await read(token, `/cashier-shifts/${result.first_shift_id}`);
    assert.equal(first.closing_counts.find(row => row.currency === "KHR").expected_minor, 4000);
    const last = await read(token, `/cashier-shifts/${result.last_shift_id}`);
    assert.equal(last.closing_counts.find(row => row.payment_type_id === cash && row.currency === "USD").expected_minor, 175);
    assert.equal(last.closing_counts.find(row => row.payment_type_id === cashKHR && row.currency === "KHR").expected_minor, 0);
    assert.ok(last.closing_counts.every(row => row.variance_minor === 0));
    const day = await read(token, `/working-days/${result.day_id}`);
    assert.equal(day.opened_at, result.opened_at);
    assert.ok(day.closed_at);
    assert.equal((await read(secondToken, `/working-days/${day.id}`)).id, day.id);
    const retailSales = (await read(secondToken, "/sales?status=paid")).sales;
    assert.equal(retailSales.length, 1);
    assert.equal(retailSales[0].id, result.side_sale_id);
    const retail = await read(secondToken, `/sales/${result.side_sale_id}`);
    assert.equal(retail.working_day_id, day.id);
    assert.equal(retail.shift_id, result.side_shift_id);
    assert.equal(retail.total_minor, 251);
    assert.equal(retail.table_id, null);
    const retailShift = await read(secondToken, `/cashier-shifts/${result.side_shift_id}`);
    assert.equal(retailShift.closing_counts.find(row => row.payment_type_id === cash && row.currency === "USD").expected_minor, 1151);
    assert.ok(retailShift.closing_counts.every(row => row.variance_minor === 0));
    await read(token, `/sales/${result.side_sale_id}`, 404);
    await read(secondToken, `/sales/${result.server_sale_id}`, 404);
    const audit = (await read(token, "/store-operations/recoveries")).recoveries;
    assert.ok(audit.length >= 3);
    assert.deepEqual(audit.map(row => row.command_id).sort(), result.approved_commands.sort());
    assert.ok(audit.every(row => row.operator_id === "cashier" && row.approved_by === "owner"));
    assert.equal((await read(token, "/store-authority")).authority, null);
  },
);

test("the documented smoke script opens, settles, renders a receipt, and closes", async () => {
  const branch="smoke-script-branch";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Smoke script')",branch,branch).run();
  const profile = await newProfile("Smoke script", {
    working_day_enabled: true,
    cashier_shift_enabled: true,
  }, branch);
  const address = await runtime.ready;
  const env = {
    ...process.env,
    POS_API_BASE: address.href,
    POS_BUSINESS_SLUG: "cafe",
    POS_EMAIL: emailFor("owner"),
    POS_PASSWORD: "fixture-password",
    POS_PROFILE_ID: profile.id,
    POS_PRODUCT_ID: "coffee",
    POS_RUN_ID: randomUUID(),
    POS_DEMO_QR_REFERENCE: "isolated-demo-qr",
    POS_DEMO_SAME_DAY: "1",
  };
  const script = resolve(root, "docs/examples/pos-api-smoke.mjs");
  const opened = await exec(process.execPath, [script, "open"], { env });
  const { POS_WORKING_DAY_ID, POS_SHIFT_ID, POS_SALE_ID } = JSON.parse(
    opened.stdout,
  );
  const settled = await exec(process.execPath, [script, "settle"], {
    env: { ...env, POS_WORKING_DAY_ID, POS_SHIFT_ID, POS_SALE_ID },
  });
  assert.match(settled.stdout, /Total 251 USD minor units/);
  assert.match(settled.stdout, /"variance_minor": 0/);
  const token = await start(profile);
  const sale = await read(token, `/sales/${POS_SALE_ID}`);
  assert.equal(sale.status, "paid");
  assert.deepEqual(
    sale.payments.map((entry) => entry.amount_minor),
    [126, 125],
  );
  assert.ok(
    (await read(token, `/working-days/${POS_WORKING_DAY_ID}`)).closed_at,
  );
});

test("KHR sales keep table and product snapshots and reconcile a reversal under a renamed drawer configuration", async () => {
  const otherMain = await prepare(
    "SELECT id FROM branches WHERE business_id='other' AND is_default=1",
  ).first("id");
  await db.batch([
    prepare(
      "UPDATE businesses SET currency='KHR',secondary_exchange_rate=0.00025 WHERE id='other'",
    ),
    prepare("UPDATE products SET price_cents=1000.5 WHERE id='other-product'"),
    prepare(
      "INSERT INTO table_groups(id,business_id,branch_id,name) VALUES ('test-group','other',?,'Main')",
      otherMain,
    ),
    prepare(
      `INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token)
      VALUES ('test-table','other',?,'test-group','K','Table K','other-token')`,
      otherMain,
    ),
  ]);
  const email = emailFor("stranger");
  const otherAdmin = (
    await status(
      await request("/api/auth/login", null, "POST", {
        email,
        passwordProof: proofFor(email),
        authVersion: version,
      }),
      200,
    )
  ).token;
  const oldCash = (
    await adminWrite(
      "/payment-types",
      "POST",
      { name: "Original cash", kind: "cash" },
      201,
      otherAdmin,
    )
  ).id;
  const newCash = (
    await adminWrite(
      "/payment-types",
      "POST",
      { name: "Replacement cash", kind: "cash" },
      201,
      otherAdmin,
    )
  ).id;
  const usdCash = (await adminWrite("/payment-types", "POST", {
    name: "USD drawer", kind: "cash", currency: "USD",
  }, 201, otherAdmin)).id;
  const khrSeries=(await adminWrite("/profile-options","GET",undefined,200,otherAdmin)).document_series;
  const config = (id) => ({
    sale_series_id:khrSeries.find(row=>row.table_name==="sales").id,
    cashier_shift_series_id:khrSeries.find(row=>row.table_name==="cashier_shifts").id,
    cashier_shift_enabled: true,
    table_mode: "required",
    default_payment_type_id: id,
    payment_types: [{ id, currency: "KHR" }, { id: usdCash, currency: "USD" }],
  });
  const profile = await adminWrite(
    "/profiles",
    "POST",
    {
      name: "KHR register",
      branch_id: otherMain,
      config: config(oldCash),
    },
    201,
    otherAdmin,
  );
  const token = await start(profile, await login("stranger", "other"));
  const shift = await write(token, "/cashier-shifts", {});
  const lines = [{ product_id: "other-product", quantity: 1 }];
  const sale = await write(token, "/sales", { table_id: "test-table", lines });
  assert.equal(sale.total_minor, 1001);
  await write(
    token,
    `/sales/${sale.id}/checkout`,
    {
      revision: 1,
      expected_total_minor: 1001,
      payments: [
        { payment_type_id: usdCash, currency: "USD", amount_minor: 25 },
        { payment_type_id: oldCash, currency: "KHR", amount_minor: 1 },
      ],
    },
    200,
  );
  await closeShift(token, shift, await reconciliation(token, shift));
  await adminWrite(
    `/profiles/${profile.id}`,
    "PATCH",
    { config: config(newCash) },
    200,
    otherAdmin,
  );
  await db.batch([
    prepare("DELETE FROM products WHERE id='other-product'"),
    prepare("DELETE FROM restaurant_tables WHERE id='test-table'"),
  ]);
  const stored = await read(token, `/sales/${sale.id}`);
  assert.equal(stored.table_label, "Table K");
  assert.equal(stored.lines[0].product_name, "Other");
  const next = await write(token, "/cashier-shifts", {
    opening_cash: [
      { payment_type_id: usdCash, currency: "USD", amount_minor: 100 },
      { payment_type_id: newCash, currency: "KHR", amount_minor: 1000 },
    ],
  });
  const closedCounts = await reconciliation(token, shift);
  const rejectedEdit = await write(token, `/sales/${sale.id}/reopen`, {
    revision: stored.revision, reason: "Do not edit the closed period",
  }, 409);
  assert.equal(rejectedEdit.code, "BILL_CORRECTION_PERIOD_CLOSED");
  const refund = await write(token, `/sales/${sale.id}/reverse`, {
    reason: "Refund approved",
  });
  assert.equal(refund.shift_id, next.id);
  assert.equal(refund.reverses_sale_id, sale.id);
  const original = await read(token, `/sales/${sale.id}`);
  assert.equal(original.status, "paid");
  assert.equal(original.shift_id, shift.id);
  assert.equal(original.total_minor, stored.total_minor);
  assert.deepEqual(await reconciliation(token, shift), closedCounts);
  const counts = await reconciliation(token, next);
  assert.deepEqual(
    [...counts.counts].sort((a, b) => a.currency.localeCompare(b.currency)).map((row) => [
      row.payment_type_id,
      row.currency,
      row.expected_minor,
    ]),
    [
      [newCash, "KHR", 999],
      [usdCash, "USD", 75],
    ],
  );
  await closeShift(token, next, counts);
});

test("paid refunds post to a new working day without reopening or changing the old period", async () => {
  const f=await saleTypeFixture("refund-later-day");
  const profile=await f.profile("Refund register",{working_day_enabled:true,cashier_shift_enabled:true,
    payment_types:f.settings.payment_types.map(type=>({...type,allow_cash_float:true}))});
  const token=await start(profile,f.discovery);
  const firstDay=await write(token,"/working-days",{});
  const firstShift=await write(token,"/cashier-shifts",{});
  const bill=await write(token,"/sales",{lines:[f.line]});
  const paid=await write(token,"/sales/"+bill.id+"/checkout",{revision:bill.revision,expected_total_minor:bill.total_minor,payments:[f.tender(bill.total_minor)]},200);
  await closeShift(token,firstShift,await reconciliation(token,firstShift));
  await write(token,"/working-days/"+firstDay.id+"/close",{},200);
  const oldCounts=await reconciliation(token,firstShift);
  const nextDay=await write(token,"/working-days",{});
  const nextShift=await write(token,"/cashier-shifts",{opening_cash:[f.tender(1000)]});
  const body={revision:paid.revision,reason:"Refund in the next working period",expected_total_minor:paid.total_minor,
    expected_context:{business_date:nextDay.business_date,working_day_id:nextDay.id,shift_id:nextShift.id}};
  assert.equal((await write(token,"/sales/"+paid.id+"/reopen",body,409)).code,"BILL_CORRECTION_PERIOD_CLOSED");
  const retryKey=randomUUID();
  const refunded=await write(token,"/sales/"+paid.id+"/reverse",body,201,retryKey);
  assert.equal(refunded.working_day_id,nextDay.id);
  assert.equal(refunded.shift_id,nextShift.id);
  assert.equal(refunded.reverses_sale_id,paid.id);
  assert.equal(refunded.total_minor,-paid.total_minor);
  assert.deepEqual(await write(token,"/sales/"+paid.id+"/reverse",body,201,retryKey),refunded);
  assert.equal((await write(token,"/sales/"+paid.id+"/reverse",body,409)).code,"SALE_ALREADY_REVERSED");
  const original=await read(token,"/sales/"+paid.id);
  assert.equal(original.status,"paid");assert.equal(original.working_day_id,firstDay.id);assert.equal(original.shift_id,firstShift.id);
  assert.deepEqual(original.lines,paid.lines);assert.deepEqual(original.payments,paid.payments);
  assert.deepEqual(await reconciliation(token,firstShift),oldCounts);
  assert.ok((await read(token,"/working-days/"+firstDay.id)).closed_at);
  const preview=await reconciliation(token,nextShift);
  assert.equal(preview.counts[0].expected_minor,1000-paid.total_minor);
  await closeShift(token,nextShift,preview);
  await write(token,"/working-days/"+nextDay.id+"/close",{},200);
});

test("a required table setting becomes active when the cashier closes the shift", async () => {
  const settings = { table_mode: "optional", cashier_shift_enabled: true };
  const profile = await newProfile("Table mode after shift", settings);
  const token = await start(profile);
  const shift = await write(token, "/cashier-shifts", {});
  const queued = await adminWrite(`/profiles/${profile.id}`, "PATCH", {
    config: profileConfig({ ...settings, table_mode: "required" }),
  }, 200);

  assert.equal(queued.config.table_mode, "optional");
  assert.equal(queued.pending_config.table_mode, "required");
  assert.equal((await read(token, "/context")).profile.config.table_mode, "optional");

  await closeShift(token, shift, await reconciliation(token, shift));
  const afterSignIn = await read(await start(profile), "/context");
  assert.equal(afterSignIn.profile.config.table_mode, "required");
  assert.ok(afterSignIn.profile.version > queued.version);
});

test("POS profiles restrict table groups to their branch and apply the saved group order", async () => {
  await db.batch([
    prepare(`INSERT INTO table_groups(id,business_id,branch_id,name,sort_order)
      VALUES ('group-room','cafe',?,'Dining room',1),('group-bar','cafe',?,'Bar',2)`, main, main),
    prepare(`INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token)
      VALUES ('table-room','cafe',?,'group-room','Room','Room table','public-room'),
        ('table-bar','cafe',?,'group-bar','Bar','Bar table','public-bar')`, main, main),
  ]);
  const groups = ["group-bar", "group-room"];
  const config = { table_mode: "required", table_group_ids: groups };
  for (const invalidGroups of [[], ["group-bar", "group-bar"], ["other-patio"]]) {
    await adminWrite("/profiles", "POST", {
      name: "Invalid groups",
      branch_id: main,
      config: profileConfig({ ...config, table_group_ids: invalidGroups }),
    }, 400);
  }

  const profile = await newProfile("Ordered table groups", config);
  assert.deepEqual(profile.config.table_group_ids, groups);
  const token = await start(profile);
  const tableIds = async (query = "") => (await read(token, "/tables" + query)).tables.map(({ id }) => id);
  assert.deepEqual(await tableIds(), ["table-bar", "table-room"]);
  assert.deepEqual((await read(token, "/table-groups")).table_groups.map(g => g.id), groups);
  assert.deepEqual(await tableIds("?page_size=1&page=2"), ["table-room"]);
  await write(token, "/sales", { lines: [coffee()], table_id: "table-a" }, 404);
  const bill = await write(token, "/sales", { lines: [coffee()], table_id: "table-bar" });
  const nextGroups = ["group-room", "group-bar"];
  const pending = await adminWrite(`/profiles/${profile.id}`, "PATCH", {
    config: profileConfig({ ...config, table_group_ids: nextGroups }),
  }, 200);
  assert.deepEqual(pending.pending_config.table_group_ids, nextGroups);
  assert.deepEqual(await tableIds(), ["table-bar", "table-room"]);
  await write(token, `/sales/${bill.id}/cancel`, { revision: bill.revision, reason: "Test" }, 200);
  assert.deepEqual(await tableIds(), ["table-room", "table-bar"]);
  assert.deepEqual((await read(token, "/table-groups")).table_groups.map(g => g.id), nextGroups);

  const legacy = await newProfile("Legacy table groups");
  await prepare("UPDATE pos_profiles SET config_json=json_remove(config_json,'$.table_group_ids') WHERE id=?", legacy.id).run();
  const legacyTables = (await read(await start(legacy), "/tables")).tables.map(({ id }) => id);
  assert.ok(legacyTables.includes("table-a"));
  assert.deepEqual(legacyTables.filter((id) => ["table-room", "table-bar"].includes(id)), ["table-room", "table-bar"]);
});

test("POS table creation is branch scoped, validates numbers and replays safely", async () => {
  const f = await saleTypeFixture("pos-table-create");
  const group = "pos-table-create-main";
  const other = "pos-table-create-other";
  const foreign = "pos-table-create-foreign";
  await db.batch([
    prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?, ?, 'other', 'Other')", foreign, f.business),
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Main')", group, f.business, f.branch),
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Extra')", other, f.business, f.branch),
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Foreign')", foreign, f.business, foreign),
  ]);
  const profile = await f.profile("Table creator", { table_mode: "optional", table_group_ids: [group] });
  const token = await start(profile, f.discovery);
  const key = randomUUID();
  const input = { group_id: group, code: " U04 ", shape: "oval", background_color: "#d9b99b" };
  assert.equal((await read(token, "/context")).capabilities.table_creation, true);
  await write(token, "/tables", { ...input, code: " " }, 400);
  await write(token, "/tables", { ...input, code: "x".repeat(31) }, 400);
  await write(token, "/tables", { ...input, shape: "square" }, 400);
  await write(token, "/tables", { ...input, background_color: "tan" }, 400);
  await write(token, "/tables", { ...input, group_id: other }, 404);
  await write(token, "/tables", { ...input, group_id: foreign }, 404);
  const created = await write(token, "/tables", input, 201, key);
  assert.equal(created.code, "U04");
  assert.equal(created.label, "U04");
  assert.equal(created.group_id, group);
  assert.deepEqual(created.layout_appearance, { shape: "oval", background_color: "#D9B99B" });
  assert.equal(await prepare("SELECT branch_id FROM restaurant_tables WHERE id=?", created.id).first("branch_id"), f.branch);
  assert.deepEqual(await write(token, "/tables", input, 201, key), created);
  assert.equal((await write(token, "/tables", { ...input, code: "u04" }, 409)).code, "TABLE_NUMBER_EXISTS");
  assert.equal((await write(token, "/tables", { ...input, code: "U05" }, 409, key)).code, "IDEMPOTENCY_CONFLICT");
  const listed = (await read(token, "/tables")).tables.find(row => row.id === created.id);
  assert.deepEqual(listed.layout_appearance, created.layout_appearance);
  const cashier = "pos-table-create-cashier";
  await account(cashier, f.business, "editor");
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: [cashier] }, 200, f.token);
  const till = await start(profile, await login(cashier, f.business));
  await write(till, "/tables", { ...input, code: "U05" }, 403);
});

test("POS table groups append and reorder within branch and profile scope", async () => {
  const f = await saleTypeFixture("pos-group-management");
  const all = await start(await f.profile("All groups", { table_mode: "optional" }), f.discovery);
  const key = randomUUID();
  const main = await write(all, "/table-groups", { name: " Main " }, 201, key);
  const deck = await write(all, "/table-groups", { name: "Deck" });
  const ids = async token => (await read(token, "/table-groups")).table_groups.map(group => group.id);
  assert.equal(main.name, "Main");
  assert.equal(main.branch_id, f.branch);
  assert.equal((await read(all, "/context")).capabilities.table_group_management, true);
  assert.deepEqual(await write(all, "/table-groups", { name: " Main " }, 201, key), main);
  assert.equal((await write(all, "/table-groups", { name: "main" }, 409)).code, "TABLE_GROUP_NAME_EXISTS");
  await write(all, "/table-groups", { name: " " }, 400);
  assert.deepEqual(await ids(all), [main.id, deck.id]);
  const reorder = (token, group_ids, expected = 200) =>
    write(token, "/table-groups/order", { group_ids }, expected, randomUUID(), "PUT");
  await reorder(all, [deck.id], 409);
  await reorder(all, [deck.id, deck.id], 400);
  await reorder(all, [deck.id, main.id]);
  assert.deepEqual(await ids(all), [deck.id, main.id]);

  const profile = await f.profile("Selected groups", { table_mode: "optional", table_group_ids: [deck.id] });
  const limited = await start(profile, f.discovery);
  const terrace = await write(limited, "/table-groups", { name: "Terrace" });
  assert.deepEqual(await ids(limited), [deck.id, terrace.id]);
  await reorder(limited, [main.id, terrace.id], 409);
  await reorder(limited, [terrace.id, deck.id]);
  assert.deepEqual(await ids(limited), [terrace.id, deck.id]);
  assert.deepEqual(await ids(all), [deck.id, main.id, terrace.id]);

  const cashier = "pos-group-management-cashier";
  await account(cashier, f.business, "editor");
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: [cashier] }, 200, f.token);
  const till = await start(profile, await login(cashier, f.business));
  await write(till, "/table-groups", { name: "Cashier group" }, 403);
  await reorder(till, [deck.id, terrace.id], 403);
});

test("POS table edits and removal preserve linked bookings, online orders and sales", async () => {
  const f = await saleTypeFixture("pos-table-actions");
  const profile = await f.profile("Table actions", { table_mode: "optional" });
  const token = await start(profile, f.discovery);
  const group = await write(token, "/table-groups", { name: "Dining" });
  const make = code => write(token, "/tables", { code, group_id: group.id });
  const clean = await make("T01"), booked = await make("T02"), ordered = await make("T03"), sold = await make("T04");
  const layoutPath = `/table-groups/${group.id}/layout`;
  const layout = { version: 1, canvas: { width: 1200, height: 800 }, tables: [clean, booked, ordered, sold].map((table, i) =>
    ({ table_id: table.id, shape: "rectangle", x: i * 170, y: 10, width: 150, height: 100 })) };
  const current = await write(token, layoutPath, { revision: 0, table_layout_config: layout }, 200, randomUUID(), "PUT");
  const path = table => "/tables/" + table.id;
  const preview = async table => (await read(token, path(table) + "/removal")).mode;
  const remove = (table, mode, expected = 200) => write(token, path(table), { mode }, expected, randomUUID(), "DELETE");
  const edit = await write(token, path(clean), { group_id: group.id, code: "U01", shape: "circle",
    background_color: "#d9b99b", layout_revision: current.table_layout_revision }, 200, randomUUID(), "PUT");
  assert.deepEqual(edit.table.layout_appearance, { shape: "circle", background_color: "#D9B99B" });
  assert.equal(edit.table.label, "U01");
  const placement = edit.group.table_layout_config.tables[0];
  assert.equal(placement.shape, "circle");
  assert.equal(placement.width, placement.height);

  assert.equal(await preview(booked), "delete");
  await prepare(`INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,
    arrival_at,timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_version,terms_text,table_id)
    VALUES ('table-action-booking',?,?, 'fixture','fixture','2027-01-04','12:00','2027-01-04T05:00:00Z',
      'Asia/Phnom_Penh',2,'Guest','000','none','','','confirmed','v1','Fixture terms',?)`, f.business, f.branch, booked.id).run();
  assert.equal((await remove(booked, "delete", 409)).code, "TABLE_REMOVAL_CHANGED");
  await prepare(`INSERT INTO orders(id,business_id,branch_id,table_id,posting_date,total_quantity,total_amount,currency,submission_id,submission_hash,order_number)
    VALUES ('table-action-order',?,?,?,'2027-01-04',1,10,'USD','fixture','fixture','270104-001')`, f.business, f.branch, ordered.id).run();
  const sale = await write(token, "/sales", { table_id: sold.id, lines: [f.line] });

  for (const table of [booked, ordered, sold]) {
    assert.equal(await preview(table), "disable");
    assert.equal((await remove(table, "disable")).mode, "disable");
    assert.equal(await prepare("SELECT is_active FROM restaurant_tables WHERE id=?", table.id).first("is_active"), 0);
  }
  assert.equal(await preview(clean), "delete");
  assert.equal((await remove(clean, "delete")).mode, "delete");
  assert.equal(await prepare("SELECT id FROM restaurant_tables WHERE id=?", clean.id).first("id"), null);
  assert.equal(await prepare("SELECT table_id FROM bookings WHERE id='table-action-booking'").first("table_id"), booked.id);
  assert.equal(await prepare("SELECT table_id FROM orders WHERE id='table-action-order'").first("table_id"), ordered.id);
  assert.equal(await prepare("SELECT table_id FROM sales WHERE id=?", sale.id).first("table_id"), sold.id);
  assert.deepEqual((await read(token, "/tables")).tables, []);
  assert.deepEqual((await read(token, layoutPath)).table_layout_config.tables, []);
});

test("POS table reactivation keeps disabled tables scoped and restores the same table", async () => {
  const f = await saleTypeFixture("pos-table-reactivation");
  const profile = await f.profile("Tables", { table_mode: "optional" });
  const token = await start(profile, f.discovery);
  const dining = await write(token, "/table-groups", { name: "Dining" });
  const patio = await write(token, "/table-groups", { name: "Patio" });
  const disabled = await write(token, "/tables", {
    code: "P01", group_id: patio.id, shape: "oval", background_color: "#D9B99B",
  });
  const active = await write(token, "/tables", { code: "D01", group_id: dining.id });
  const sale = await write(token, "/sales", { table_id: disabled.id, lines: [f.line] });
  await write(token, `/tables/${disabled.id}`, { mode: "disable" }, 200, randomUUID(), "DELETE");
  const enablePath = `/tables/${disabled.id}/enable`;

  assert.equal((await read(token, "/context")).capabilities.table_reactivation, true);
  assert.deepEqual((await read(token, "/tables")).tables.map(row => row.id), [active.id]);
  assert.deepEqual((await read(token, "/tables/disabled?page_size=1")).tables.map(row => row.id), [disabled.id]);
  assert.deepEqual((await read(token, "/tables/disabled?page=2&page_size=1")).tables, []);

  const restrictedProfile = await f.profile("Dining only", { table_mode: "optional", table_group_ids: [dining.id] });
  const restricted = await start(restrictedProfile, f.discovery);
  assert.deepEqual((await read(restricted, "/tables/disabled")).tables, []);
  await write(restricted, enablePath, {}, 404);

  const cashier = "pos-table-reactivation-cashier";
  await account(cashier, f.business, "editor");
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: [cashier] }, 200, f.token);
  const till = await start(profile, await login(cashier, f.business));
  await read(till, "/tables/disabled", 403);
  await write(till, enablePath, {}, 403);
  assert.equal((await read(token, "/tables/disabled")).tables[0].is_active, 0);

  const key = randomUUID();
  const enabled = await write(token, enablePath, {}, 200, key);
  assert.deepEqual(enabled, { ...disabled, is_active: 1 });
  assert.deepEqual(await write(token, enablePath, {}, 200, key), enabled);
  assert.deepEqual(await write(token, enablePath, {}, 200), enabled);
  assert.deepEqual((await read(token, "/tables/disabled")).tables, []);
  assert.equal((await read(token, "/tables")).tables.find(row => row.id === disabled.id).open_sale_id, sale.id);
  assert.equal(await prepare("SELECT table_id FROM sales WHERE id=?", sale.id).first("table_id"), disabled.id);
});

test("table layouts round-trip JSON with scoped access, validation, revision checks and safe retries", async () => {
  await prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES ('layout-excluded','cafe',?,'Excluded layout')", main).run();
  const profile = await newProfile("Layout editor", { table_group_ids: ["patio"] });
  const token = await start(profile);
  const endpoint = "/table-groups/patio/layout";
  assert.equal((await read(token, "/context")).capabilities.table_layout_config, true);
  const groups = await read(token, "/table-groups?page_size=1");
  assert.deepEqual(groups.table_groups.map(g => g.id), ["patio"]);
  assert.equal(groups.table_groups[0].table_layout_config, null);
  assert.equal(groups.table_groups[0].table_layout_revision, 0);
  assert.equal((await read(token, "/table-groups?page_size=1&page=2")).table_groups.length, 0);
  await read(token, "/table-groups/other-patio/layout", 404);
  await read(discovery, "/table-groups", 403);
  await status(await request(prefix + endpoint, null), 401);
  const config = { version: 1, canvas: { width: 1200, height: 800 }, tables: [
    { table_id: "table-a", x: 40.5, y: 60, width: 160, height: 100, shape: "rounded_rectangle" },
  ] };
  const payload = { revision: 0, table_layout_config: config };
  const key = randomUUID();
  const saved = await write(token, endpoint, payload, 200, key, "PUT");
  assert.deepEqual(saved.table_layout_config, config);
  assert.equal(saved.table_layout_revision, 1);
  assert.deepEqual(await read(token, endpoint), saved);
  assert.deepEqual((await read(token, "/table-groups")).table_groups[0], saved);
  assert.deepEqual(await write(token, endpoint, payload, 200, key, "PUT"), saved);
  assert.equal((await write(token, endpoint, payload, 409, randomUUID(), "PUT")).code, "TABLE_LAYOUT_CONFLICT");
  await write(token, endpoint, { ...payload, revision: 1 }, 409, key, "PUT");
  await status(await request(prefix + endpoint, token, "PUT", { ...payload, revision: 1 }), 400);
  for (const bad of [
    "{}", [], { ...config, version: 2 }, { ...config, canvas: { width: 0, height: 800 } },
    { ...config, tables: [...config.tables, ...config.tables] },
    ...[{ x: -1 }, { width: 0 }, { y: 790 }, { shape: "triangle" }, { shape: "circle" },
      { table_id: "table-b" }, { table_id: "missing" }, { x: "40" }, { shape: ["circle"] }]
      .map(overrides => ({ ...config, tables: [{ ...config.tables[0], ...overrides }] })),
  ]) await write(token, endpoint, { revision: 1, table_layout_config: bad }, 400, randomUUID(), "PUT");
  assert.equal((await read(token, endpoint)).table_layout_revision, 1);
  const shared = await start(await newProfile("Shared layout reader", { table_group_ids: ["patio"] }));
  assert.deepEqual((await read(shared, endpoint)).table_layout_config, config);
  const disabled = await start(await newProfile("No table layouts", { table_mode: "disabled" }));
  assert.deepEqual((await read(disabled, "/table-groups")).table_groups, []);
  await write(disabled, endpoint, { revision: 1, table_layout_config: null }, 404, randomUUID(), "PUT");
  const excluded = await start(await newProfile("Other layout group", { table_group_ids: ["layout-excluded"] }));
  await read(excluded, endpoint, 404);
  await write(excluded, endpoint, { revision: 1, table_layout_config: null }, 404, randomUUID(), "PUT");
  const foreign = await start(await newProfile("Foreign layout", {}, "other-branch"));
  await write(foreign, endpoint, { revision: 1, table_layout_config: null }, 404, randomUUID(), "PUT");
  const cleared = await write(token, endpoint, { revision: 1, table_layout_config: null }, 200, randomUUID(), "PUT");
  assert.equal(cleared.table_layout_config, null);
  assert.equal(cleared.table_layout_revision, 2);
  const race = await Promise.all(["circle", "oval"].map(shape => request(prefix + endpoint, token, "PUT", {
    revision: 2,
    table_layout_config: { ...config, tables: [{ ...config.tables[0], width: 100, height: 100, shape }] },
  }, randomUUID())));
  assert.deepEqual(race.map(response => response.status).sort(), [200, 409]);
  for (const response of race) await response.json();
  assert.equal((await read(token, endpoint)).table_layout_revision, 3);
  await prepare("UPDATE restaurant_tables SET is_active=0 WHERE id='table-a'").run();
  try {
    await write(token, endpoint, { revision: 3, table_layout_config: config }, 400, randomUUID(), "PUT");
  } finally {
    await prepare("UPDATE restaurant_tables SET is_active=1 WHERE id='table-a'").run();
  }
  assert.equal((await read(excluded, "/table-groups")).table_groups[0].id, "layout-excluded", "empty groups are listed");
  await write(token, endpoint, { revision: 3, table_layout_config: null }, 200, randomUUID(), "PUT");
  assert.equal((await read(token, "/tables")).tables[0].id, "table-a");
});

test("payment types keep their selected currency in profiles and at checkout", async () => {
  const cashUsd = await adminWrite("/payment-types", "POST", {
    name: "Cash USD", kind: "cash", currency: "USD",
  });
  const cashRiel = await adminWrite("/payment-types", "POST", {
    name: "Cash Riel", kind: "cash", currency: "KHR",
  });
  assert.equal(cashUsd.currency, "USD");
  assert.equal(cashRiel.currency, "KHR");
  assert.equal((await adminWrite(`/payment-types/${cash}`, "GET", undefined, 200)).currency, null);
  await adminWrite("/payment-types", "POST", { name: "Cash EUR", kind: "cash", currency: "EUR" }, 400);
  await adminWrite(`/payment-types/${cashUsd.id}`, "PATCH", { currency: "EUR" }, 400);
  assert.equal((await adminWrite(`/payment-types/${cashUsd.id}`, "PATCH", { currency: "KHR" }, 200)).currency, "KHR");
  assert.equal((await adminWrite(`/payment-types/${cashUsd.id}`, "PATCH", { currency: "USD" }, 200)).currency, "USD");
  assert.equal((await adminWrite(`/payment-types/${cashUsd.id}`, "PATCH", { name: "USD cash" }, 200)).currency, "USD");

  const legacy = await adminWrite("/payment-types", "POST", { name: "Legacy cash", kind: "cash" });
  const legacyProfile = await newProfile("Legacy cash currency", {
    payment_types: [{ id: legacy.id, currency: "USD", allow_cash_float: true }],
    default_payment_type_id: legacy.id,
  });
  const path = "/payment-types/" + legacy.id;
  const selectRiel = await adminWrite(path, "PATCH", { currency: "KHR" }, 409);
  assert.match(selectRiel.error, /business currency/);
  assert.equal((await adminWrite(path, "GET", undefined, 200)).currency, null);

  const legacyToken = await start(legacyProfile);
  const openShift = await write(legacyToken, "/cashier-shifts", {});
  const busy = await adminWrite(path, "PATCH", { currency: "KHR" }, 409);
  assert.match(busy.error, /affected POS shifts and bills/);
  await closeShift(legacyToken, openShift, await reconciliation(legacyToken, openShift));

  assert.equal((await adminWrite(path, "PATCH", { currency: "USD" }, 200)).currency, "USD");
  const updated = await adminWrite("/profiles/" + legacyProfile.id, "GET", undefined, 200);
  assert.equal(updated.version, legacyProfile.version);
  assert.deepEqual(updated.config.payment_types, [
    { id: legacy.id, currency: "USD", allow_cash_float: true },
  ]);
  const refreshed = await read(legacyToken, "/context");
  assert.deepEqual(refreshed.payment_types.map(({ id, currency }) => ({ id, currency })), [
    { id: legacy.id, currency: "USD" },
  ]);

  const paymentTypes = [
    { id: cashUsd.id, currency: "USD" },
    { id: cashRiel.id, currency: "KHR" },
  ];
  await adminWrite("/profiles", "POST", {
    name: "Invalid payment currency",
    branch_id: main,
    config: profileConfig({
      default_payment_type_id: cashUsd.id,
      payment_types: [{ id: cashUsd.id, currencies: ["USD", "KHR"] }],
    }),
  }, 400);
  const profile = await newProfile("Fixed payment currencies", {
    default_payment_type_id: cashUsd.id,
    payment_types: paymentTypes,
  });
  const choices = await adminWrite("/profile-options", "GET", undefined, 200);
  assert.ok(choices.payment_types.some(({ id, currency }) => id === cashRiel.id && currency === "KHR"));
  const token = await start(profile);
  const context = await read(token, "/context");
  assert.deepEqual(context.payment_types.map(({ id, currency }) => ({ id, currency })), paymentTypes);
  assert.ok(context.payment_types.every(type => !Object.hasOwn(type, "currencies")));
  const reorderedTypes = [...paymentTypes].reverse();
  const reordered = await adminWrite("/profiles/" + profile.id, "PATCH", {
    config: profileConfig({ payment_types: reorderedTypes, default_payment_type_id: cashUsd.id }),
  }, 200);
  assert.deepEqual(reordered.config.payment_types, reorderedTypes);
  const refreshedContext = await read(token, "/context");
  assert.deepEqual(refreshedContext.profile.config.payment_types.map(({ id }) => id), [cashRiel.id, cashUsd.id]);
  assert.deepEqual(refreshedContext.payment_types.map(({ id }) => id), [cashRiel.id, cashUsd.id]);
  assert.equal(refreshedContext.profile.config.default_payment_type_id, cashUsd.id);
  const bill = await write(token, "/sales", { lines: [coffee()] });
  const checkout = (payment, expected) => write(token, `/sales/${bill.id}/checkout`, {
    revision: bill.revision,
    expected_total_minor: bill.total_minor,
    payments: [payment],
  }, expected);
  await checkout(cashPayment(bill.total_minor, "USD", { payment_type_id: cashRiel.id }), 400);
  const paid = await checkout(cashPayment(bill.total_minor, "USD", { payment_type_id: cashUsd.id }), 200);
  assert.equal(paid.payments[0].currency, "USD");
});

test("payment type groups round-trip without changing historical tender kinds", async () => {
  const paymentGroups = [
    ["Cash", "cash"],
    ["Credit Card", "card"],
    ["Bank", "other"],
    ["QR Payment", "qr"],
    ["On Account", "other"],
    ["FOC", "other"],
    ["Other", "other"],
  ];
  const types = [];
  for (const [group, kind] of paymentGroups) {
    const result = await adminWrite("/payment-types", "POST", {
      name: "Group test " + group,
      payment_type_group: group,
      currency: "USD",
    });
    assert.equal(result.payment_type_group, group);
    assert.equal(result.kind, kind);
    types.push(result);
  }
  const [drawer, , bank] = types;
  const existing = await adminWrite("/payment-types/" + cash, "GET", undefined, 200);
  assert.equal(existing.payment_type_group, "Cash");
  await adminWrite("/payment-types/" + bank.id, "PATCH", { payment_type_group: "Check" }, 400);

  const profile = await newProfile("Editable payment groups", {
    cashier_shift_enabled: true,
    payment_types: [{ id: drawer.id, currency: "USD" }, { id: bank.id, currency: "USD" }],
    default_payment_type_id: drawer.id,
  });
  const token = await start(profile);
  const path = "/payment-types/" + bank.id;
  assert.equal((await read(token, "/context")).payment_types.find(({ id }) => id === bank.id).payment_type_group, "Bank");
  const duplicateCash = await adminWrite(path, "PATCH", { payment_type_group: "Cash" }, 409);
  assert.match(duplicateCash.error, /duplicate cash currency/);

  const shift = await write(token, "/cashier-shifts", {});
  const reclassified = await adminWrite(path, "PATCH", { payment_type_group: "Other" }, 200);
  assert.equal(reclassified.payment_type_group, "Other");
  assert.equal(reclassified.kind, "other");
  const busy = await adminWrite(path, "PATCH", { payment_type_group: "QR Payment" }, 409);
  assert.match(busy.error, /affected POS shifts and bills/);
  await closeShift(token, shift, await reconciliation(token, shift));

  const edited = await adminWrite(path, "PATCH", { payment_type_group: "QR Payment" }, 200);
  assert.equal(edited.kind, "qr");
  assert.equal(edited.payment_type_group, "QR Payment");
  const reloaded = await adminWrite("/profiles/" + profile.id, "GET", undefined, 200);
  assert.equal(reloaded.version, profile.version + 1);
  const historical = await prepare("SELECT payment_types_json FROM cashier_shifts WHERE id=?", shift.id)
    .first("payment_types_json");
  const savedBank = JSON.parse(historical).find((entry) => entry.id === bank.id);
  assert.equal(savedBank.kind, "other");
  assert.equal(savedBank.payment_type_group, "Bank");
});

test("cash float permissions apply per payment type for the lifetime of a shift", async () => {
  const paymentTypes = [
    { id: cash, currency: "USD", allow_cash_float: false },
    { id: cashKHR, currency: "KHR", allow_cash_float: false },
    { id: qr, currency: "USD", allow_cash_float: true },
  ];
  const profile = await newProfile("Payment type cash floats", { payment_types: paymentTypes });
  assert.equal(profile.config.cashier_shift_enabled, true);
  assert.deepEqual(profile.config.payment_types, paymentTypes);
  const token = await start(profile);
  const startup = await read(token, "/context");
  assert.deepEqual(startup.profile.config.payment_types, [
    { id: cash, payment_type: "Cash", currency: "USD", allow_cash_float: false, require_customer: false },
    { id: cashKHR, payment_type: "KHR drawer", currency: "KHR", allow_cash_float: false, require_customer: false },
    { id: qr, payment_type: "QR", currency: "USD", allow_cash_float: true, require_customer: false },
  ]);
  const tender = (amount, id = qr) => cashPayment(amount, "USD", { payment_type_id: id });
  await write(token, "/cashier-shifts", { opening_cash: [tender(100, cash)] }, 400);
  const shift = await write(token, "/cashier-shifts", { opening_cash: [tender(100)] });
  const movement = (id, expected) => write(token, `/cashier-shifts/${shift.id}/cash-floats`, {
    ...tender(25, id), kind: "cash_in", reason: "Opening adjustment",
  }, expected);
  await movement(cash, 400);
  const changed = paymentTypes.map((type) => ({ ...type, allow_cash_float: type.id === cash }));
  const pending = await adminWrite(`/profiles/${profile.id}`, "PATCH", {
    config: profileConfig({ payment_types: changed }),
  }, 200);
  assert.deepEqual(pending.pending_config.payment_types, changed);
  await movement(qr, 201);
  const floats = await read(token, `/cashier-shifts/${shift.id}/cash-floats`);
  assert.equal(floats.cash_floats.length, 2);
  assert.ok(floats.cash_floats.every((float) => float.payment_type_id === qr));
  const counts = await reconciliation(token, shift);
  const qrCount = counts.counts.find((row) => row.payment_type_id === qr);
  assert.equal(qrCount.payment_kind, "qr");
  assert.equal(qrCount.expected_minor, 125);
  const bill = await write(token, "/sales", { lines: [coffee()] });
  await write(token, `/sales/${bill.id}/checkout`, {
    revision: bill.revision, expected_total_minor: bill.total_minor,
    payments: [tender(bill.total_minor, cash)],
  }, 200);
  await closeShift(token, shift, await reconciliation(token, shift));
  await write(token, "/cashier-shifts", { opening_cash: [tender(100)] }, 400);
  await write(token, "/cashier-shifts", { opening_cash: [tender(100, cash)] });
});

test("shift management keeps the count blind and preserves the previous close after reopening", async () => {
  const config = { working_day_enabled: true, cashier_shift_enabled: true, show_cash_float_closing_amount: false };
  const profile = await newProfile("Shift review front till", config);
  const another = await newProfile("Shift review patio", config);
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: ["cashier"] }, 200);
  const manager = await start(profile);
  const cashier = await start(profile, await login("cashier"));
  const patio = await start(another);
  const day = await write(manager, "/working-days", {});
  const shift = await write(cashier, "/cashier-shifts", {
    opening_cash: [{ payment_type_id: cash, currency: "USD", amount_minor: 1000 }],
  });
  const patioShift = await write(patio, "/cashier-shifts", {});
  const shiftPath = `/cashier-shifts/${shift.id}`;
  const dayPath = `/working-days/${day.id}`;
  const readiness = await read(manager, dayPath + "/summary");
  assert.equal(readiness.register_count, 2);
  assert.ok(readiness.shifts.some((row) => row.id === patioShift.id && row.profile_name === "Shift review patio"));
  await read(cashier, dayPath + "/summary", 403);
  await read(cashier, `/cashier-shifts/${patioShift.id}/summary?scope=branch`, 404);
  const blind = await reconciliation(cashier, shift);
  assert.ok(blind.counts.length > 0);
  assert.ok(blind.counts.every((row) => !("expected_minor" in row)));
  const counts = blind.counts.map(({ payment_type_id, currency }) => ({
    payment_type_id, currency, declared_minor: payment_type_id === cash ? 700 : 0,
  }));
  const input = { activity_revision: blind.activity_revision, counts };
  const review = await write(cashier, shiftPath + "/reconciliation", input, 200);
  assert.equal(review.counts.find((row) => row.payment_type_id === cash).variance_minor, -300);
  assert.equal((await read(cashier, shiftPath + "/summary")).drawer_counts.length, 0);
  assert.equal((await read(manager, shiftPath + "/summary")).drawer_counts
    .find((row) => row.payment_type_id === cash).expected_minor, 1000);
  const key = randomUUID();
  const movement = { ...cashPayment(100), kind: "cash_in", reason: "add_change", reason_code: "add_change" };
  const saved = await write(cashier, shiftPath + "/cash-floats", movement, 201, key);
  assert.equal((await read(cashier, "/commands/" + key)).result.id, saved.id);
  assert.equal((await write(cashier, shiftPath + "/cash-floats", movement, 201, key)).id, saved.id);
  assert.equal((await write(cashier, shiftPath + "/reconciliation", input, 409)).code, "RECONCILIATION_CHANGED");
  const preview = await reconciliation(cashier, shift);
  const updated = { ...input, activity_revision: preview.activity_revision,
    counts: input.counts.map(row => ({ ...row,
      note: row.payment_type_id === cash ? "Cash shortage after recount" : null,
    })),
  };
  const closed = await write(cashier, shiftPath + "/close", updated, 200);
  assert.equal(closed.closing_counts.find((row) => row.payment_type_id === cash).variance_minor, -400);
  assert.equal((await read(cashier, shiftPath + "/summary")).closing_counts.length, counts.length);
  await write(cashier, shiftPath + "/reopen", { reason: "Count again" }, 403);
  const reopened = await write(manager, shiftPath + "/reopen", { reason: "Count again" }, 200);
  assert.equal(reopened.closed_at, null);
  assert.equal(reopened.closing_counts.length, 0);
  assert.equal(reopened.activity_revision, updated.activity_revision + 1);
  const audit = await adminWrite("/shift-audit", "GET", undefined, 200);
  const audited = audit.events.find((row) => row.action === "close_shift" && row.reference === shift.id);
  assert.equal(JSON.parse(audited.counts_json).find((row) => row.payment_type_id === cash).variance_minor, -400);
  await closeShift(manager, shift, await reconciliation(manager, shift));
  await closeShift(patio, patioShift, await reconciliation(patio, patioShift));
  const history = await read(patio, `/cashier-shifts?closed=true&scope=branch&profile_id=${profile.id}&business_date=${day.business_date}`);
  assert.deepEqual(history.cashier_shifts.map((row) => row.id), [shift.id]);
  await write(manager, dayPath + "/close", {}, 200);
  await write(manager, shiftPath + "/reopen", { reason: "Day already closed" }, 409);
});

test("bill posting dates and counter cover follow profile settings", async () => {
  for (const workingDay of [false, true]) {
    const profile = await newProfile("Bill date " + workingDay, {
      table_mode: "disabled", working_day_enabled: workingDay,
      cashier_shift_enabled: false, prompt_guest_cover: true,
    });
    const token = await start(profile);
    const day = workingDay ? await write(token, "/working-days", {}) : null;
    const context = await read(token, "/context");
    assert.equal(context.capabilities.bill_information, true);
    const posting = "2026-01-15";
    const expected = { business_date: day?.business_date ?? context.local_date,
      working_day_id: day?.id ?? null, shift_id: null };
    await write(token, "/sales", { lines: [coffee()], posting_date: "2026-02-30", expected_context: expected }, 400);
    const bill = await write(token, "/sales", { lines: [coffee()], guest_cover: 3,
      posting_date: posting, expected_context: expected });
    assert.equal(bill.business_date, posting);
    assert.equal(bill.guest_cover, 3);
    await adminWrite("/profiles/" + profile.id, "PATCH", { config: profileConfig({
      table_mode: "disabled", working_day_enabled: workingDay, cashier_shift_enabled: false, prompt_guest_cover: false,
    }) }, 200);
    assert.equal((await read(token, "/context")).profile.config.prompt_guest_cover, false);
    const updated = await write(token, `/sales/${bill.id}`, { revision: bill.revision,
      note: "Keep bill information", expected_context: expected }, 200, randomUUID(), "PATCH");
    assert.equal(updated.business_date, posting);
    assert.equal(updated.guest_cover, 3);
    const paid = await write(token, `/sales/${bill.id}/checkout`, { revision: updated.revision,
      expected_total_minor: updated.total_minor, expected_context: expected,
      payments: [cashPayment(updated.total_minor)] }, 200);
    assert.equal(paid.business_date, posting);
    assert.equal(paid.guest_cover, 3);
    if (day) await write(token, `/working-days/${day.id}/close`, {}, 200);
  }
  const locked = await newProfile("Shift locks posting date", {
    table_mode: "disabled", working_day_enabled: false, cashier_shift_enabled: true,
  });
  const token = await start(locked);
  const shift = await write(token, "/cashier-shifts", { opening_cash: [cashPayment(0), cashPayment(0, "KHR")] });
  const context = await read(token, "/context");
  const rejected = await write(token, "/sales", { lines: [coffee()], posting_date: "2026-01-15",
    expected_context: { business_date: context.local_date, working_day_id: null, shift_id: shift.id } }, 409);
  assert.equal(rejected.code, "POSTING_DATE_LOCKED");
  await closeShift(token, shift, await reconciliation(token, shift));
});

test("table plan settings, real booking assignments, and guest snapshots reach the POS API", async (t) => {
  const name = "Table service";
  const config = {
    table_mode: "optional",
    table_group_ids: ["patio"],
    prompt_guest_cover: true,
    table_status_colors: { occupied: "#366f8c", bill_requested: "#a04614" },
  };
  await adminWrite("/profiles", "POST", {
    name,
    branch_id: main,
    config: profileConfig({ ...config, table_status_colors: { hold: "blue" } }),
  }, 400);
  const profile = await newProfile(name, config);
  const token = await start(profile);
  const context = await read(token, "/context");
  assert.equal(context.profile.config.prompt_guest_cover, true);
  assert.equal(context.profile.config.table_status_colors.occupied, "#366F8C");
  assert.equal(context.profile.config.table_status_colors.bill_requested, "#A04614");
  assert.equal(Object.keys(context.profile.config.table_status_colors).length, 5);

  const booking = "BK-1234567890ABCDEF";
  const overlapping = "BK-1234567890ABCDE0";
  const previousSettings = await prepare("SELECT enabled FROM branch_booking_settings WHERE branch_id=?",main).first();
  // This plan intentionally enables only bookings; do not leak it into later catalog tests.
  t.after(() => db.batch([
    prepare("DELETE FROM bookings WHERE id IN (?,?)",booking,overlapping),
    previousSettings
      ? prepare("UPDATE branch_booking_settings SET enabled=? WHERE branch_id=?",previousSettings.enabled,main)
      : prepare("DELETE FROM branch_booking_settings WHERE branch_id=?",main),
    prepare("DELETE FROM business_booking_settings WHERE business_id='cafe'"),
    prepare("DELETE FROM business_subscriptions WHERE id='pos-reservations'"),
    prepare("DELETE FROM subscription_plans WHERE id='pos-reservations'"),
  ]));
  const timezone = context.business.timezone;
  const dateFormat = new Intl.DateTimeFormat("en-CA", {timeZone:timezone,year:"numeric",month:"2-digit",day:"2-digit"});
  const timeFormat = new Intl.DateTimeFormat("en-GB", {timeZone:timezone,hour:"2-digit",minute:"2-digit",hourCycle:"h23"});
  const laterToday = new Date(Date.now() + 2 * 60 * 60_000);
  const arrival = dateFormat.format(laterToday) === context.local_date
    ? laterToday : new Date(Date.now() + 10 * 60_000);
  await db.batch([
    prepare("INSERT INTO business_booking_settings(business_id,enabled) VALUES ('cafe',1)"),
    prepare("INSERT INTO branch_booking_settings(business_id,branch_id,enabled) VALUES ('cafe',?,1) ON CONFLICT DO UPDATE SET enabled=1",main),
    prepare("INSERT INTO subscription_plans(id,code,name,pos_enabled,features_json) VALUES ('pos-reservations','pos-reservations','POS and bookings',1,?)", JSON.stringify(["bookings"])),
    prepare("INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES ('pos-reservations','cafe','pos-reservations','active')"),
    ...[booking, overlapping].map((id) =>
      prepare(`INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,
        timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_language,terms_version,terms_text)
        VALUES (?,'cafe',?,?,'test',?,?,?,?,4,'Guest','012345678','indoor','','','confirmed','en','1','Terms')`,
        id, main, id, dateFormat.format(arrival), timeFormat.format(arrival), arrival.toISOString(), timezone)),
  ]);
  const path = (id) => "/api/admin/bookings/" + id;
  const assignment = (id, tableId, expectedTableId = null) =>
    request(path(id) + "/table", admin, "PATCH", { tableId, expectedTableId });
  const detail = await status(await request(path(booking), admin), 200);
  assert.ok(detail.tableOptions.some(({ id }) => id === "table-a"));
  assert.ok(!detail.tableOptions.some(({ id }) => id === "table-b"));
  await status(await assignment(booking, "table-b"), 409);
  await status(await assignment(booking, "table-a"), 200);
  await status(await assignment(overlapping, "table-a"), 409);
  const table = async () => (await read(token, "/tables")).tables.find(({ id }) => id === "table-a");
  await prepare("UPDATE bookings SET status='requested' WHERE id=?",booking).run();
  const requested = await table();
  assert.equal(requested.status, "available");
  assert.equal(requested.booking, null);
  await prepare("UPDATE bookings SET status='confirmed' WHERE id=?",booking).run();
  const reserved = await table();
  assert.equal(reserved.status, "booked");
  assert.equal(reserved.booking_pax, 4);
  assert.deepEqual(reserved.booking, {
    id: booking, status: "confirmed", guestName: "Guest", pax: 4,
    arrivalDate: dateFormat.format(arrival), arrivalTime: timeFormat.format(arrival),
    releaseAt: (await prepare("SELECT release_at FROM bookings WHERE id=?",booking).first()).release_at
      ?? new Date(+arrival + 2 * 60 * 60_000).toISOString(),
  });

  const counter = await write(token, "/sales", { lines: [coffee()], guest_cover: 4 });
  assert.equal(counter.guest_cover, 4);
  await write(token, `/sales/${counter.id}/cancel`, { revision: counter.revision, reason: "Counter cover check" }, 200);
  await write(token, "/sales", { lines: [coffee()], table_id: "table-a", guest_cover: 0 }, 400);
  const bill = await write(token, "/sales", { lines: [coffee()], table_id: "table-a", guest_cover: 4 });
  assert.equal(bill.guest_cover, 4);
  const occupied = await table();
  assert.equal(occupied.status, "occupied");
  assert.equal(occupied.guest_cover, 4);
  assert.equal(occupied.booking.id, booking);
  assert.deepEqual(occupied.pending_sales.map(row => row.id), [bill.id]);
  const moved = await status(await request(prefix + "/sales/" + bill.id, token, "PATCH",
    { revision: bill.revision, table_id: null }, randomUUID()), 200);
  assert.equal(moved.guest_cover, null);
  assert.equal((await table()).status, "booked");
  await write(token, `/sales/${bill.id}/cancel`, { revision: moved.revision, reason: "Test" }, 200);
  await status(await assignment(booking, null, "table-a"), 200);
  const unassigned = await table();
  assert.equal(unassigned.status, "available");
  assert.equal(unassigned.booking, null);
});

test("booking POS handoff resumes one sale, reprices the quote, and releases combined tables",async t=>{
 const profile=await newProfile("Booking register",{table_mode:"optional",default_sale_type:"pickup"}),token=await start(profile);
 const other=await start(await newProfile("Other booking register",{table_mode:"optional"}));
 const id="BK-ABCDEF2345678910",second="BK-ABCDEF2345678911", now=new Date().toISOString();
 const branchSetting=await prepare("SELECT 1 FROM branch_booking_settings WHERE branch_id=?",main).first();
 t.after(()=>db.batch([
  prepare("DELETE FROM bookings WHERE id IN (?,?)",id,second),
  prepare("DELETE FROM restaurant_tables WHERE id IN ('booking-side-table','booking-spare-table')"),
  ...(!branchSetting?[prepare("DELETE FROM branch_booking_settings WHERE branch_id=?",main)]:[]),
  prepare("DELETE FROM business_booking_settings WHERE business_id='cafe'"),
  prepare("DELETE FROM business_subscriptions WHERE id='bk-pos-test'"),
  prepare("DELETE FROM subscription_plans WHERE id='bk-pos-test'")
 ]));
 await db.batch([
  prepare("INSERT INTO business_booking_settings(business_id,enabled) VALUES ('cafe',1)"),
  prepare("INSERT INTO branch_booking_settings(business_id,branch_id,enabled) VALUES ('cafe',?,1) ON CONFLICT DO UPDATE SET enabled=1",main),
  prepare("INSERT INTO subscription_plans(id,code,name,pos_enabled,features_json) VALUES ('bk-pos-test','bk-pos-test','Booking',1,?)",JSON.stringify(["bookings"])),
  prepare("INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES ('bk-pos-test','cafe','bk-pos-test','active')"),
  prepare(`INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_version,terms_text,table_id,quote_json)
   VALUES (?,'cafe',?,?,'hash',?,'12:00',?,'Asia/Phnom_Penh',2,'Guest','','','','','confirmed','','','table-a',?)`,id,main,id,now.slice(0,10),now,JSON.stringify([{productId:"coffee",productName:"Coffee",portionId:"large",menuId:"menu",quantity:2,note:"",unitPrice:1,currency:"USD"}]))
 ]);
 const feed = "/bookings/arrivals";
 const {today} = await read(token,feed);
 const {timezone} = await prepare("SELECT timezone FROM businesses WHERE id='cafe'").first();
 assert.equal(today,new Intl.DateTimeFormat("en-CA",{timeZone:timezone,year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date()));
 const day = delta => new Date(Date.parse(today+"T12:00:00Z")+86400000*delta).toISOString().slice(0,10);
 const arrivalId = i => "BK-"+i.toString(16).toUpperCase().padStart(16,"0");
 const arrival = (i,delta,state,branch=main) => prepare(
   `INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,
     timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_version,terms_text)
    VALUES (?,'cafe',?,?,'arrival-feed-test',?,'12:00',?,?,2,?,?,'','','',?,'','')`,
   arrivalId(i),branch,arrivalId(i),day(delta),day(delta)+"T12:00:00Z",timezone,"Feed guest "+i,"555-"+i,state);
 t.after(()=>prepare("DELETE FROM bookings WHERE request_hash='arrival-feed-test'").run());
 await db.batch([arrival(1,0,"confirmed"),arrival(2,0,"checked_in"),arrival(3,1,"requested"),
   arrival(4,-1,"checked_in"),arrival(5,0,"no_show"),arrival(6,1,"cancelled"),arrival(7,0,"requested","other-branch"),
   ...Array.from({length:48},(_,i)=>arrival(i+10,2,"confirmed"))]);
 const expectedArrivals = await prepare(`SELECT count(*) AS count FROM bookings
   WHERE business_id='cafe' AND branch_id=? AND arrival_date=? AND status IN ('requested','confirmed')`,main,today).first();
 assert.equal((await read(token,feed+"?count_only=1")).arrivalCount,expectedArrivals.count);
 const firstPage = await read(token,feed+"?q=FeEd");
 assert.equal(firstPage.bookings.length,50);
 assert.equal(firstPage.hasMore,true);
 assert.deepEqual(firstPage.bookings.slice(0,3).map(b=>b.id),[1,2,3].map(arrivalId));
 const lastPage = await read(token,feed+"?q=feed&page=2");
 assert.deepEqual(lastPage.bookings.map(b=>b.id),[arrivalId(57)]);
 assert.equal(lastPage.hasMore,false);
 for (const q of ["555-57",arrivalId(57).toLowerCase()]) {
   assert.deepEqual((await read(token,feed+"?q="+q)).bookings.map(b=>b.id),[arrivalId(57)]);
 }
 assert.deepEqual((await read(token,feed+"?q=%25")).bookings,[]);
 await read(token,feed+"?page=0",400);
 await read(token,"/bookings/"+arrivalId(7),404);
 assert.deepEqual((await read(token,"/bookings/"+id)).booking.tableLabels,["Table A"]);
 const extra="booking-side-table";
 const earlier=new Date(Date.now()-3*3600000).toISOString(), estimate=new Date(Date.now()-3600000).toISOString();
 await prepare("INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token) SELECT ?,business_id,branch_id,group_id,'BK-EXTRA','Combined table',? FROM restaurant_tables WHERE id='table-a'",extra,extra).run();
 const spare = "booking-spare-table";
 await prepare("INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token) SELECT ?,business_id,branch_id,group_id,'BK-SPARE','Spare table',? FROM restaurant_tables WHERE id='table-a'",spare,spare).run();
 const seatingId = arrivalId(70);
 await arrival(70,0,"requested").run();
 const pendingToday = await read(token,feed+"?today_only=1&q=feed");
 assert.deepEqual(pendingToday.bookings.map(b=>b.id),[1,70].map(arrivalId));
 assert.equal(pendingToday.hasMore,false);
 const seatingPath = "/bookings/" + seatingId;
 const options = async () => Object.fromEntries(
   (await read(token,seatingPath + "/table-availability")).tables.map(table => [table.id, table.state]),
 );
 const seating = (body, expected=200, key=randomUUID()) =>
   write(token,seatingPath + "/seating",body,expected,key);
 assert.equal((await read(token,seatingPath)).booking.canAssignTables,true);
 assert.equal((await options())["table-a"],"booked");
 assert.equal((await seating({revision:1,tableId:extra,extraTables:["table-a"]},409)).code,"BOOKING_TABLE_BOOKED");
 await seating({revision:1,tableId:extra,extraTables:[extra]},400);
 assert.equal((await seating({revision:1,tableId:"table-b",extraTables:[]},409)).code,"BOOKING_TABLE_UNAVAILABLE");
 assert.equal((await read(token,seatingPath)).booking.revision,1);

 const active = await write(token,"/sales",{lines:[coffee()],table_id:extra});
 assert.equal((await options())[extra],"occupied");
 assert.equal((await seating({revision:1,tableId:extra,extraTables:[]},409)).code,"BOOKING_TABLE_OCCUPIED");
 await write(token,"/sales/" + active.id + "/cancel",{revision:active.revision,reason:"Seating test complete"},200);

 await prepare(`INSERT INTO pos_store_authorities
   (business_id,branch_id,device_id,epoch,timezone,enrolled_at,enrolled_by)
   VALUES ('cafe',?,'seating-test-device','seating-test-epoch',?,CURRENT_TIMESTAMP,'test')`,main,timezone).run();
 try {
   const booking = (await read(token,seatingPath)).booking;
   const review = await read(token,"/bookings/"+id+"/check-in");
   assert.equal(review.storeHandoff,true);
   assert.equal(review.table.id,"table-a");
   assert.equal(booking.canAssignTables,true);
   assert.equal(booking.seatingRestriction,null);
   const availability = await options();
   assert.equal(availability[extra],"available");
   assert.equal(availability["table-a"],"booked");
   assert.equal((await seating({revision:1,tableId:"table-a",extraTables:[]},409)).code,"BOOKING_TABLE_BOOKED");

   const seatingKey = randomUUID();
   const selection = {revision:1,tableId:extra,extraTables:[spare]};
   const assigned = (await seating(selection,200,seatingKey)).booking;
   assert.equal(assigned.tableId,extra);
   assert.deepEqual(assigned.extraTables,[spare]);
   assert.deepEqual((await read(token,seatingPath)).booking.tableLabels,["Combined table","Spare table"]);
   assert.equal((await seating(selection,200,seatingKey)).booking.revision,2);
   assert.equal((await seating({revision:1,tableId:null,extraTables:[]},409)).code,"BOOKING_CHANGED");
   const cleared = (await seating({revision:2,tableId:null,extraTables:[]})).booking;
   assert.equal(cleared.tableId,null);
   assert.deepEqual(cleared.extraTables,[]);
   assert.deepEqual(cleared.tableLabels,[]);
   assert.equal((await read(token,seatingPath)).booking.tableId,null);
 } finally {
   await prepare("DELETE FROM pos_store_authorities WHERE epoch='seating-test-epoch'").run();
 }
 await prepare("UPDATE bookings SET extra_tables_json=?,arrival_at=?,estimate_at=?,release_at=? WHERE id=?",JSON.stringify([extra]),earlier,estimate,estimate,id).run();
 await prepare(`INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_version,terms_text,table_id)
   VALUES (?,'cafe',?,?,'later',?,'14:00',?,'Asia/Phnom_Penh',2,'Later party','','','','','confirmed','','',?)`,second,main,second,now.slice(0,10),now,extra).run();
 const path="/bookings/"+id;
 const catalog=await read(token,"/catalog?product_id=coffee");
 const portion=catalog.products[0].portions[0];
 await prepare("UPDATE bookings SET quote_json=json_set(quote_json,'$[0].portionId',?) WHERE id=?",portion?.id||"",id).run();
 const quotedFree={menuId:"menu",menuName:"Menu",productId:"coffee",productName:"Coffee",portionId:portion?.id||"",portionName:portion?.label||"",currency:"USD",quantity:2,
   basePrice:portion?.price_minor??catalog.products[0].price_minor,priceOverride:400,isFree:true,unitPrice:0,note:"Guest welcome drink",
   modifiers:[{groupId:"discount",id:"less",name:"Less",price:-5}]};
 await prepare("UPDATE bookings SET quote_json=json_insert(quote_json,'$[#]',json(?)) WHERE id=?",JSON.stringify(quotedFree),id).run();
 const key=randomUUID();
 const handoff=await write(token,path+"/start-check-in",{revision:1},200,key);
 assert.equal(handoff.items[0].priceChanged,true);
 assert.equal(handoff.items[0].currentUnitPrice,portion?.price_minor??catalog.products[0].price_minor);
 assert.equal(handoff.items[1].currentUnitPrice,quotedFree.basePrice-5);
 assert.deepEqual(handoff.items[1].modifiers,quotedFree.modifiers);
 assert.equal(handoff.items[1].unitPrice,0);
 assert.deepEqual(await write(token,path+"/start-check-in",{revision:1},200,key),handoff);
 await write(other,path+"/start-check-in",{revision:2},409);
 assert.equal((await read(token,path)).operation.id,handoff.operationId);
 const body={lines:[coffee()],table_id:"table-a",guest_cover:2};
 const sale=await write(token,"/sales",body,201,handoff.saleCommandKey);
 assert.equal((await write(token,"/sales",body,201,handoff.saleCommandKey)).id,sale.id);
 await write(token,path+"/abandon-check-in",{operationId:handoff.operationId,revision:2},409);
 const link={saleId:sale.id,operationId:handoff.operationId,revision:2};
 const linkKey=randomUUID();
 assert.equal((await write(token,path+"/complete-check-in",link,200,linkKey)).status,"checked_in");
 assert.equal((await write(token,path+"/complete-check-in",link,200,linkKey)).status,"checked_in");
 assert.ok((await read(token,"/bookings")).bookings.some(b=>b.id===id&&b.extra_table_ids.includes(extra)));
 const floor = (await read(token,"/tables")).tables;
 const primary = floor.find(table => table.id === "table-a");
 const additional = floor.find(table => table.id === extra);
 assert.equal(primary.status,"occupied");
 assert.equal(primary.booking,null);
 assert.equal(primary.booking_pax,null);
 assert.equal(primary.pending_sales[0].id,sale.id);
 assert.equal(additional.status,"booked");
 assert.equal(additional.booking.id,second);
 assert.equal(additional.booking.status,"confirmed");
 await write(other,"/bookings/"+second+"/start-check-in",{revision:1},409);
 assert.equal((await read(other,"/bookings/"+second)).booking.status,"confirmed");
 assert.equal((await write(token,path+"/checkout",{revision:3},200)).status,"checked_out");
 assert.ok(!(await read(token,"/bookings")).bookings.some(b=>b.id===id));
 const next=await write(other,"/bookings/"+second+"/start-check-in",{revision:1},200);
 await write(other,"/bookings/"+second+"/abandon-check-in",{revision:2,operationId:next.operationId},200);
 await write(other,"/sales",{lines:[coffee()],table_id:extra,guest_cover:2},409,next.saleCommandKey);
 await write(token,"/sales/"+sale.id+"/cancel",{revision:sale.revision,reason:"Test finished"},200);

 const checkinId = arrivalId(75), emptyId = arrivalId(76);
 const checkin = "/bookings/" + checkinId + "/check-in";
 const emptyCheckin = "/bookings/" + emptyId + "/check-in";
 const quoted = {...quotedFree, isFree:false, unit:"Pot", note:"No ice", unitPrice:250, discountBps:500};
 const skipped = {...quoted, note:"Skip this line"};
 const current = {...quoted, note:"Use the new price", discountBps:0, discountMinor:10};
 await db.batch([
   arrival(75,0,"confirmed"), arrival(76,0,"confirmed"),
   prepare("INSERT INTO pos_customers(id,business_id,name,phone_number) VALUES ('booking-match','cafe','Matched guest','+855 (12) 345 678')"),
   prepare("UPDATE bookings SET table_id=?,extra_tables_json=?,quote_json=?,guest_phone='012 345 678' WHERE id=?",
     spare, JSON.stringify(["table-a"]), JSON.stringify([quoted, quotedFree, skipped, current]), checkinId),
 ]);
 t.after(()=>prepare("DELETE FROM pos_customers WHERE id='booking-match' OR phone_number IN ('099998877','099998876')").run());
 await read(token, "/bookings/" + seatingId + "/check-in", 409);
 const occupiedBill = await write(token,"/sales",{lines:[coffee()],table_id:spare});
 const preview = await read(token,checkin);
 assert.equal(preview.table.occupied,true);
 assert.equal(preview.table.id,spare);
 assert.deepEqual(preview.matches.map(customer=>customer.id),["booking-match"]);
 assert.equal(preview.items[0].priceChanged,true);
 const choices = { revision:preview.revision, priceKey:preview.priceKey, shareTable:true,
   customerId:"booking-match", items:[{index:0,price:"quote"},{index:1,price:"current"},{index:3,price:"current"}] };
 assert.equal((await write(token,checkin,{...choices,shareTable:false},409)).code,"BOOKING_TABLE_OCCUPIED");
 assert.equal((await write(token,checkin,{...choices,customerId:null},409)).code,"BOOKING_CUSTOMER_CHANGED");
 assert.equal((await write(token,checkin,{...choices,priceKey:"stale"},409)).code,"BOOKING_PRICES_CHANGED");
 const checkinKey = randomUUID();
 const draft = await write(token,checkin,choices,201,checkinKey);
 assert.equal(draft.status,"open");
 assert.equal(draft.table_id,spare);
 assert.equal(draft.additional_table_bill,true);
 assert.equal(draft.customer_id,"booking-match");
 assert.equal(draft.sale_type,"pickup");
 assert.equal(draft.document_number,null);
 assert.equal(draft.booking.id,checkinId);
 assert.equal(draft.booking.status,"checked_in");
 assert.deepEqual(draft.lines.map(line=>line.note),["No ice","Guest welcome drink","Use the new price"]);
 assert.equal(draft.lines[0].unit,"Pot");
 assert.equal(draft.lines[0].portion_id,quoted.portionId || null);
 assert.equal(draft.lines[0].unit_price_minor,250);
 assert.equal(draft.lines[0].discount_bps,500);
 assert.equal(draft.lines[0].modifiers[0].id,"less");
 assert.equal(draft.lines[1].is_free,true);
 assert.equal(draft.lines[1].unit_price_minor,0);
 assert.equal(draft.lines[2].unit_price_minor,preview.items[3].currentPrice);
 assert.equal(draft.lines[2].discount_minor,10);
 assert.ok(draft.lines.every(line=>line.status==="new"));
 assert.equal((await write(token,checkin,choices,201,checkinKey)).id,draft.id);
 assert.equal((await read(token,"/bookings/"+checkinId)).booking.saleId,draft.id);
 assert.equal((await read(token,"/sales/"+draft.id)).booking.status,"checked_in");
 const submitted = await write(token,"/sales/"+draft.id+"/submit",{
   hosted_revision:draft.revision,expected_total_minor:draft.total_minor,
   lines:draft.lines.map(line=>({
     product_id:line.product_id,portion_id:line.portion_id,price_list_id:line.price_list_id,quantity:line.quantity,
     line_key:line.line_key,order_session:randomUUID(),note:line.note,modifier_ids:line.modifiers.map(m=>m.id),
     base_price_override_minor:line.base_price_override_minor,price_change_reason:line.price_change_reason,
     discount_minor:line.discount_bps ? 0 : line.discount_minor,discount_bps:line.discount_bps,is_free:line.is_free,
   })),
 },200);
 assert.equal(submitted.status,"submitted");
 assert.equal(submitted.lines[0].unit_price_minor,250);
 assert.equal(submitted.lines[0].unit,"Pot");
 assert.ok(submitted.lines.every(line=>line.status==="submitted"));
 await write(token,"/bookings/"+checkinId+"/checkout",{revision:preview.revision+1},200);
 assert.equal((await read(token,"/sales/"+draft.id)).booking.status,"checked_out");
 for (const bill of [submitted, occupiedBill])
   await write(token,"/sales/"+bill.id+"/cancel",{revision:bill.revision,reason:"Test finished"},200);

 await prepare("UPDATE bookings SET table_id=?,guest_phone='099998877' WHERE id=?",spare,emptyId).run();
 const empty = await read(token,emptyCheckin);
 assert.equal(empty.table.occupied,false);
 assert.deepEqual(empty.matches,[]);
 const emptyDraft = await write(token,emptyCheckin,{
   revision:empty.revision,priceKey:empty.priceKey,items:[],customerId:null,shareTable:false,
 },201);
 assert.equal(emptyDraft.status,"open");
 assert.deepEqual(emptyDraft.lines,[]);
 assert.equal((await read(token,"/customers/"+emptyDraft.customer_id)).phone_number,"099998877");
 await write(token,"/bookings/"+emptyId+"/checkout",{revision:empty.revision+1},200);
 await write(token,"/sales/"+emptyDraft.id+"/cancel",{revision:emptyDraft.revision,reason:"Test finished"},200);

 const formBooking = arrivalId(79);
 const formPath = "/bookings/" + formBooking + "/check-in";
 await db.batch([arrival(79,0,"confirmed"),
   prepare("UPDATE bookings SET table_id=?,guest_phone='099998855' WHERE id=?",spare,formBooking)]);
 const formReview = await read(token,formPath);
 assert.equal(formReview.customerForm,true);
 assert.deepEqual(formReview.matches,[]);
 const form = {
   revision:formReview.revision,priceKey:formReview.priceKey,items:[],customerId:null,shareTable:false,
   newCustomer:{name:"Updated booking customer",phone_number:"099998876",email:"guest@example.test"},
 };
 assert.equal((await write(token,formPath,{
   ...form,newCustomer:{...form.newCustomer,email:"bad email"},
 },400)).code,"INVALID_REQUEST");
 assert.equal((await write(token,formPath,{
   ...form,newCustomer:{...form.newCustomer,phone_number:"012345678"},
 },409)).code,"BOOKING_NEW_CUSTOMER_MATCH");
 assert.equal((await read(token,"/bookings/"+formBooking)).booking.status,"confirmed");
 const formKey = randomUUID();
 const formSale = await write(token,formPath,form,201,formKey);
 assert.equal((await write(token,formPath,form,201,formKey)).customer_id,formSale.customer_id);
 const newCustomer = await read(token,"/customers/"+formSale.customer_id);
 for (const [field,value] of Object.entries(form.newCustomer))
   assert.equal(newCustomer[field],value);
 assert.equal(formSale.booking.status,"checked_in");
 await write(token,"/bookings/"+formBooking+"/checkout",{revision:formReview.revision+1},200);
 await write(token,"/sales/"+formSale.id+"/cancel",{revision:formSale.revision,reason:"Test finished"},200);

 const createdCustomer = await write(token,"/customers",{
   name:"Check-in dialog customer",phone_number:"099998875",
 });
 t.after(()=>prepare("DELETE FROM pos_customers WHERE id=?",createdCustomer.id).run());
 const dialogBooking = arrivalId(80), dialogPath = "/bookings/" + dialogBooking + "/check-in";
 await db.batch([arrival(80,0,"confirmed"),
   prepare("UPDATE bookings SET table_id=? WHERE id=?",spare,dialogBooking)]);
 const dialogReview = await read(token,dialogPath);
 assert.deepEqual(dialogReview.matches,[]);
 const beforeCheckIn = (await read(token,feed+"?count_only=1")).arrivalCount;
 const dialogSale = await write(token,dialogPath,{
   revision:dialogReview.revision,priceKey:dialogReview.priceKey,items:[],shareTable:false,
   customerId:createdCustomer.id,useSelectedCustomer:true,
 });
 assert.equal(dialogSale.customer_id,createdCustomer.id);
 assert.equal((await read(token,feed+"?count_only=1")).arrivalCount,beforeCheckIn-1);
 await write(token,"/bookings/"+dialogBooking+"/checkout",{revision:dialogReview.revision+1},200);
 await write(token,"/sales/"+dialogSale.id+"/cancel",{revision:dialogSale.revision,reason:"Test finished"},200);

 const storeToken = await start(profile);
 const deviceId = randomUUID();
 const publicKey = generateKeyPairSync("ed25519").publicKey.export({ format: "jwk" }).x;
 await write(storeToken, "/devices", {
   device_id: deviceId, device_name: "Booking store server",
   public_key: Buffer.from(publicKey, "base64url").toString("hex"),
 });
 const epoch = randomUUID(), storeId = arrivalId(77), storePath = "/bookings/" + storeId + "/check-in";
 const discardId = arrivalId(78), discardPath = "/bookings/" + discardId + "/check-in";
 await db.batch([
   prepare(`UPDATE pos_profiles SET config_json=json_set(config_json,
     '$.working_day_enabled',json('true'),'$.catalog_mode','category','$.selected_ids',json('["food"]')) WHERE id=?`,profile.id),
   arrival(77,0,"confirmed"), arrival(78,0,"confirmed"),
   prepare("UPDATE bookings SET status='cancelled' WHERE id=?",second),
   prepare("UPDATE bookings SET table_id=?,quote_json=?,guest_phone='012345678' WHERE id=?",
     spare, JSON.stringify([quoted]), storeId),
   prepare("UPDATE bookings SET table_id=?,guest_phone='012345678' WHERE id=?",extra,discardId),
   prepare(`INSERT INTO pos_store_authorities
     (business_id,branch_id,device_id,epoch,timezone,enrolled_at,enrolled_by)
     VALUES ('cafe',?,?,?,?,CURRENT_TIMESTAMP,'test')`,main,deviceId,epoch,timezone),
 ]);
 try {
   assert.deepEqual((await read(token,"/catalog?product_id=coffee")).products,[]);
   const review = await read(token,storePath);
   assert.equal(review.storeHandoff,true);
   assert.equal(review.items[0].available,true);
   const choices = {revision:review.revision,priceKey:review.priceKey,customerId:"booking-match",
     shareTable:review.table.occupied,items:[{index:0,price:"quote"}]};
   const key = randomUUID();
   const held = await write(token,storePath,choices,201,key);
   assert.equal(held.status,"open");
   assert.equal(held.working_day_id,null);
   assert.equal(held.receipt.store_booking_epoch,epoch);
   assert.equal(typeof held.receipt.booking_routing.coffee.allow_send_to_kitchen,"boolean");
   assert.equal(held.booking.status,"checked_in");
   assert.equal((await write(token,storePath,choices,201,key)).id,held.id);
   assert.deepEqual((await read(other,"/store-booking-drafts")).sales,[]);
   assert.deepEqual((await read(storeToken,"/store-booking-drafts")).sales.map(sale=>sale.id),[held.id]);
   assert.equal((await write(token,"/sales",{lines:[coffee()]},409)).code,"STORE_REGISTER_REQUIRED");

   const opening = {
     epoch, sequence:1, kind:"open_day", resource_id:randomUUID(),
     occurred_at:new Date().toISOString(),
     settings:{working_day_enabled:true,cashier_shift_enabled:false},
     payload:{},
   };
   const day = await write(storeToken,"/store-operations",opening);
   const event = {
     ...opening, sequence:2, kind:"submit_sale", resource_id:held.id,
     payload:{
       sale_type:held.sale_type, table_id:held.table_id, table_mode:"optional",
       table_code:held.table_code,table_label:held.table_label,guest_cover:held.guest_cover,
       additional_table_bill:held.additional_table_bill,
       currency:held.currency, exchange_rate:held.secondary_exchange_rate,
       tax_mode:held.tax_mode,tax_rate_bps:held.tax_rate_bps,tax_rule:held.tax_rule,
       customer_id:held.customer_id,customer_name:held.customer_name,
       expected_context:{business_date:day.business_date,working_day_id:day.id,shift_id:null},
       lines:held.lines.map(line=>({...line,order_session:randomUUID()})),
       total_minor:held.total_minor,receipt:{business_name:"Cafe"},
     },
   };
   const earlierSale = await write(storeToken,"/store-operations",{
     ...event, resource_id:randomUUID(),
     payload:{...event.payload,additional_table_bill:false,
       lines:event.payload.lines.map(line=>({...line,line_key:randomUUID()}))},
   });
   assert.notEqual(earlierSale.id,held.id);
   assert.equal(earlierSale.table_id,held.table_id);
   assert.equal(earlierSale.booking,null);
   const sent = await write(storeToken,"/store-operations",{
     ...event,sequence:3,payload:{...event.payload,additional_table_bill:true},
   });
   assert.equal(sent.id,held.id);
   assert.equal(sent.status,"submitted");
   assert.equal(sent.working_day_id,day.id);
   assert.equal(sent.lines[0].status,"submitted");
   assert.equal(sent.lines[0].unit,"Pot");
   assert.equal(sent.lines[0].unit_price_minor,250);
   assert.equal(sent.lines[0].note,"No ice");
   assert.equal(sent.lines[0].discount_bps,500);
   assert.equal(sent.lines[0].modifiers[0].id,"less");
   assert.equal(sent.booking.id,storeId);
   assert.deepEqual((await read(storeToken,"/store-booking-drafts")).sales,[]);

   const discardReview = await read(token,discardPath);
   const toDiscard = await write(token,discardPath,{
     revision:discardReview.revision,priceKey:discardReview.priceKey,customerId:"booking-match",
     shareTable:discardReview.table.occupied,items:[],
   });
   const discarded = await write(storeToken,"/store-operations",{
     ...event,sequence:4,kind:"cancel_sale",resource_id:toDiscard.id,payload:{reason:"Cancelled by guest"},
   },200);
   assert.equal(discarded.status,"cancelled");
   assert.deepEqual((await read(storeToken,"/store-booking-drafts")).sales,[]);
   for (const [sequence,resource_id] of [[5,held.id],[6,earlierSale.id]])
     await write(storeToken,"/store-operations",{
       ...event,sequence,kind:"cancel_sale",resource_id,payload:{reason:"Test finished"},
     },200);
   await write(storeToken,"/store-operations",{...opening,sequence:7,kind:"close_day"},200);
 } finally {
   await prepare("DELETE FROM pos_store_authorities WHERE epoch=?",epoch).run();
 }
});

test("Selling customer and group CRUD preserve legacy customers and enforce tenant and profile boundaries", async () => {
  const get = (path, expected = 200) => adminWrite(path, "GET", undefined, expected);
  const remove = (path, expected = 200) => adminWrite(path, "DELETE", undefined, expected);
  const legacy = await get("/customers/legacy-customer");
  assert.equal(legacy.name, "Legacy Customer");
  assert.equal(legacy.phone_number, null);
  assert.equal(legacy.customer_group_id, null);
  assert.equal(legacy.customer_code, null);
  assert.equal(legacy.is_membership, 0);
  assert.equal(legacy.allow_credit, 0);
  assert.ok((await get("/customers")).customers.some((row) => row.id === legacy.id));

  const { id: groupId } = await adminWrite("/customer-groups", "POST", { name: "Regulars" });
  const groupPath = "/customer-groups/" + groupId;
  await adminWrite("/customer-groups", "POST", { name: "regulars" }, 409);
  await prepare("INSERT INTO pos_customer_groups(id,business_id,name) VALUES ('foreign-group','other','Regulars')").run();
  await get("/customer-groups/foreign-group", 404);
  await remove("/customer-groups/foreign-group", 404);
  assert.deepEqual((await get("/customer-groups")).customer_groups, [{ id: groupId, name: "Regulars" }]);
  await adminWrite("/customers", "POST", { name: "Wrong group", customer_group_id: "foreign-group" }, 400);
  await adminWrite("/customers", "POST", { name: "Invalid date", dob: "2026-02-30" }, 400);
  const missingCode = await adminWrite("/customers", "POST", { name: "Missing code", is_membership: true }, 400);
  assert.equal(missingCode.error, "Customer code is required for membership");

  const fields = {
    name: "Customer with contact details",
    customer_code: "M-001",
    is_membership: true,
    external_reference: "reference-01",
    phone_number: "+855 012 345 678",
    address: "Phnom Penh",
    customer_group_id: groupId,
    gender: "Female",
    dob: "1996-02-29",
    email: "customer@example.test",
    photo: "https://example.test/customer.jpg",
  };
  const customer = await adminWrite("/customers", "POST", fields);
  const customerPath = "/customers/" + customer.id;
  assert.deepEqual(await get(customerPath), {
    ...fields, id: customer.id, is_walk_in: 0, is_membership: 1,
    customer_group_name: "Regulars", has_uploaded_photo: 0, allow_credit: 0,
    credit_balances: [], total_credit_minor: { USD: 0, KHR: 0 },
  });
  const listCustomers = (query) => get("/customers?" + new URLSearchParams(query));
  for (const term of ["CONTACT DETAILS", "m-001", "012345678", "+855 (012) 345-678"]) {
    assert.deepEqual((await listCustomers({ search: term })).customers.map(({ id }) => id), [customer.id]);
  }
  assert.deepEqual((await listCustomers({ search: "%" })).customers, []);
  await get("/customers?sort_by=unsupported", 400);
  await get("/customers?sort_direction=unsupported", 400);

  await prepare(`INSERT INTO pos_customers(id,business_id,name,customer_code,phone_number) VALUES
      ('lookup-a','cafe','Lookup Alpha','Z-02','012 123 456'),
      ('lookup-b','cafe','Lookup Beta','A-01','098 123 456'),
      ('lookup-c','cafe','Lookup Gamma',NULL,NULL),
      ('lookup-other','other','Lookup Hidden','Z-99','012 123 456')`).run();
  try {
    const order = (query) => listCustomers({ search: "lookup", ...query });
    assert.deepEqual((await order({ sort_direction: "desc" })).customers.map(({ id }) => id),
      ["lookup-c", "lookup-b", "lookup-a"]);
    assert.deepEqual((await order({ sort_by: "phone_number", sort_direction: "asc" })).customers.map(({ id }) => id),
      ["lookup-a", "lookup-b", "lookup-c"]);
    const first = await order({ sort_by: "customer_code", sort_direction: "desc", page_size: 1, page: 1 });
    const second = await order({ sort_by: "customer_code", sort_direction: "desc", page_size: 1, page: 2 });
    const last = await order({ sort_by: "customer_code", sort_direction: "desc", page_size: 1, page: 3 });
    assert.deepEqual([first.customers[0].id, second.customers[0].id, last.customers[0].id],
      ["lookup-a", "lookup-b", "lookup-c"]);
    assert.deepEqual([first.has_more, second.has_more, last.has_more], [true, true, false]);
  } finally {
    await prepare("DELETE FROM pos_customers WHERE id IN ('lookup-a','lookup-b','lookup-c','lookup-other')").run();
  }
  const edited = await adminWrite(customerPath, "PATCH", { email: null }, 200);
  assert.equal(edited.email, null);
  assert.equal(edited.phone_number, fields.phone_number);
  assert.equal((await adminWrite(customerPath, "PATCH", { allow_credit: true }, 200)).allow_credit, 1);
  await adminWrite(customerPath, "PATCH", { allow_credit: "true" }, 400);
  assert.equal((await get(customerPath)).allow_credit, 1);
  assert.equal((await adminWrite(customerPath, "PATCH", { allow_credit: false }, 200)).allow_credit, 0);
  await adminWrite(customerPath, "PATCH", { customer_code: null }, 400);
  assert.equal((await get(customerPath)).customer_code, fields.customer_code);
  await adminWrite(customerPath, "PATCH", { customer_group_id: "foreign-group" }, 400);
  await adminWrite(groupPath, "PATCH", { name: "Returning customers" }, 200);
  assert.equal((await get(customerPath)).customer_group_name, "Returning customers");
  assert.deepEqual(await remove(groupPath), { success: true });
  await get(groupPath, 404);
  assert.equal((await get(customerPath)).customer_group_id, null);

  const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aQS0AAAAASUVORK5CYII=", "base64");
  const upload = (path, method, customerFields, bytes = png) => {
    const form = new FormData();
    form.set("customer", JSON.stringify(customerFields));
    form.set("photo", new Blob([bytes], { type: "image/png" }), "customer.png");
    const encoded = new Request("http://localhost" + setup + path, { method, body: form });
    const headers = { authorization: "Bearer " + admin, "content-type": encoded.headers.get("content-type") };
    return encoded.arrayBuffer().then((body) => runtime.dispatchFetch(encoded.url, { method, headers, body }));
  };
  const created = await status(await upload("/customers", "POST", { name: "Photo customer" }), 201);
  assert.equal(created.has_uploaded_photo, 1);
  const createdPhoto = await request(setup + "/customers/" + created.id + "/photo", admin);
  assert.equal(createdPhoto.status, 200);
  assert.deepEqual(Buffer.from(await createdPhoto.arrayBuffer()), png);
  await remove("/customers/" + created.id);
  assert.equal(await prepare("SELECT count(*) AS count FROM pos_customer_photos WHERE customer_id=?", created.id).first("count"), 0);
  await status(await upload(customerPath, "PATCH", {}, Buffer.from("not an image")), 400);
  await status(await upload(customerPath, "PATCH", { customer_code: null }), 400);
  assert.equal((await get(customerPath)).has_uploaded_photo, 0);
  const uploaded = await status(await upload(customerPath, "PATCH", {}), 200);
  assert.equal(uploaded.has_uploaded_photo, 1);
  assert.equal(uploaded.photo, null);
  const photoPath = setup + customerPath + "/photo";
  assert.equal((await request(photoPath, null)).status, 401);
  const image = await request(photoPath, admin);
  assert.equal(image.headers.get("content-type"), "image/png");
  assert.equal(image.headers.get("cache-control"), "private, no-store");
  assert.deepEqual(Buffer.from(await image.arrayBuffer()), png);
  await adminWrite(customerPath, "PATCH", { is_membership: false, customer_code: null }, 200);
  assert.equal((await get(customerPath)).has_uploaded_photo, 1);
  await adminWrite(customerPath, "PATCH", { photo: null }, 200);
  assert.equal((await get(customerPath)).has_uploaded_photo, 0);
  assert.equal((await request(photoPath, admin)).status, 404);

  const profile = await newProfile("Customer defaults", { default_customer_id: customer.id });
  const token = await start(profile);
  await remove("/customers/walkin_cafe", 409);
  await remove(customerPath, 409);
  const sale = await write(token, "/sales", { customer_id: customer.id, lines: [coffee()] });
  await adminWrite("/profiles/" + profile.id, "PATCH", { config: profileConfig({ default_customer_id: null }) }, 200);
  // With an open bill, the new profile configuration is pending.
  await remove(customerPath, 409);
  await write(token, "/sales/" + sale.id + "/cancel", { revision: sale.revision, reason: "Directory test" }, 200);
  assert.deepEqual(await remove(customerPath), { success: true });
  await get(customerPath, 404);
  const savedSale = await read(token, "/sales/" + sale.id);
  assert.equal(savedSale.customer_name, fields.name);
  assert.equal(savedSale.customer_id, customer.id);
});

test("POS profile staff can manage customers and safely retry directory writes", async () => {
  const profile = await newProfile("Register customer directory");
  await adminWrite(`/profiles/${profile.id}/grants`, "PUT", { user_ids: ["cashier"] }, 200);
  const token = await start(profile, await login("cashier"));
  const group = await adminWrite("/customer-groups", "POST", { name: "Register members" });
  const getDirectory = (etag, session = token) => request(prefix + "/customers", session, "GET", undefined, undefined,
    etag ? { "if-none-match": etag } : {});
  const directory = await getDirectory();
  assert.equal(directory.headers.get("cache-control"), "private, no-store");
  const directoryTag = directory.headers.get("etag");
  assert.ok(directoryTag);
  assert.equal((await getDirectory(directoryTag)).status, 304);
  assert.equal((await getDirectory(directoryTag, discovery)).status, 403);
  assert.equal((await read(token, "/context")).capabilities.customer_directory, true);
  assert.equal((await read(token, "/context")).capabilities.customer_photo_upload, true);
  assert.equal((await read(token, "/context")).capabilities.customer_credit, true);
  assert.ok((await read(token, "/customer-groups")).customer_groups.some((row) => row.id === group.id));
  await read(discovery, "/customers", 403);
  await write(token, "/customers", { name: "Missing code", is_membership: true }, 400);

  const key = randomUUID();
  const photo = {
    content_type: "image/png",
    image: "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aQS0AAAAASUVORK5CYII=",
  };
  const fields = {
    name: "New register customer", phone_number: "012345678", customer_code: "REGISTER-123",
    is_membership: true, customer_group_id: group.id, email: "member@example.test",
    gender: "Female", dob: "1996-02-29", photo_upload: photo, allow_credit: true,
  };
  const created = await write(token, "/customers", fields, 201, key);
  assert.equal((await getDirectory(directoryTag)).status, 200);
  const path = `/customers/${created.id}`;
  assert.deepEqual(await write(token, "/customers", fields, 201, key), created);
  assert.equal((await write(token, "/customers", { ...fields, name: "Different" }, 409, key)).code, "IDEMPOTENCY_CONFLICT");
  assert.equal((await read(token, path)).customer_group_name, group.name);
  assert.equal(created.has_uploaded_photo, 1);
  assert.equal(created.allow_credit, 1);
  assert.equal(created.photo, null);
  assert.deepEqual(await read(token, path + "/photo"), photo);
  await read(discovery, path + "/photo", 403);
  await write(token, path, { photo_upload: { ...photo, image: "invalid" } }, 400, randomUUID(), "PATCH");
  const updated = await write(token, path, { email: null }, 200, randomUUID(), "PATCH");
  assert.equal(updated.email, null);
  assert.equal(updated.customer_code, fields.customer_code);
  assert.equal(updated.is_membership, 1);
  assert.equal(updated.allow_credit, 1);
  const creditKey = randomUUID();
  const creditDisabled = await write(token, path, { allow_credit: false }, 200, creditKey, "PATCH");
  assert.equal(creditDisabled.allow_credit, 0);
  assert.deepEqual(await write(token, path, { allow_credit: false }, 200, creditKey, "PATCH"), creditDisabled);
  await write(token, path, { allow_credit: 1 }, 400, randomUUID(), "PATCH");
  assert.equal((await read(token, path)).allow_credit, 0);
  assert.equal(updated.has_uploaded_photo, 1);
  assert.equal(updated.dob, fields.dob);
  assert.equal(updated.gender, fields.gender);
  assert.equal((await write(token, path, { photo: null }, 200, randomUUID(), "PATCH")).has_uploaded_photo, 0);
  await read(token, path + "/photo", 404);
  assert.ok((await read(token, "/customers?page_size=100")).customers.some((row) => row.id === created.id));
  await write(token, "/customers/walkin_cafe", {}, 409, randomUUID(), "DELETE");

  await adminWrite(`/profiles/${profile.id}`, "PATCH", { config: profileConfig({ default_customer_id: created.id }) }, 200);
  await write(token, path, {}, 409, randomUUID(), "DELETE");
  const sale = await write(token, "/sales", { customer_id: created.id, lines: [coffee()] });
  const cancel = { revision: sale.revision, reason: "Directory test" };
  assert.equal((await write(token, `/sales/${sale.id}/cancel`, cancel, 403)).code,"PERMISSION_DENIED");
  // Managing the customer directory does not grant permission to void bills.
  const owner = await start(profile);
  await write(owner, `/sales/${sale.id}/cancel`, cancel, 200);
  await adminWrite(`/profiles/${profile.id}`, "PATCH", { config: profileConfig({ default_customer_id: null }) }, 200);
  const deleteKey = randomUUID();
  assert.deepEqual(await write(token, path, {}, 200, deleteKey, "DELETE"), { success: true });
  assert.deepEqual(await write(token, path, {}, 200, deleteKey, "DELETE"), { success: true });
  await read(token, path, 404);
  assert.equal((await read(token, `/sales/${sale.id}`)).customer_name, fields.name);
});

test("bill discount skips restricted and already discounted items", async () => {
  const profile = await newProfile("Eligible discount items", {
    table_mode: "disabled", working_day_enabled: false, cashier_shift_enabled: false,
    tax_mode: "disabled", tax_rate_bps: 0,
  });
  const token = await start(profile);
  await prepare("UPDATE products SET allow_discount=0 WHERE id='food-product'").run();
  try {
    const lines = [coffee(), coffee(1, { discount_minor: 25 }),
      coffee(1, { discount_bps: 5000 }), { product_id: "food-product", quantity: 1 }];
    const base = await write(token, "/sales", { lines });
    const eligible = base.lines[0].subtotal_minor;
    const discounted = await write(token, "/sales", {
      lines, bill_discount: { percent_bps: 5000, note: "Half price" },
    });
    const half = Math.round(eligible / 2);
    assert.equal(discounted.bill_discount_amount_minor, half);
    assert.equal(discounted.total_minor, base.total_minor - half);
    const capped = await write(token, "/sales/" + discounted.id, {
      revision: discounted.revision, bill_discount: { amount_minor: eligible + 100, note: "Fixed" },
    }, 200, randomUUID(), "PATCH");
    assert.equal(capped.bill_discount_amount_minor, eligible);
    assert.equal(capped.total_minor, base.total_minor - eligible);
  } finally {
    await prepare("UPDATE products SET allow_discount=1 WHERE id='food-product'").run();
  }
});

test("splits 45 quantity bills atomically, preserves the payable total, and restores them before settlement", async () => {
  const profile = await newProfile("Split checkout", {
    table_mode: "disabled", working_day_enabled: false, cashier_shift_enabled: false,
    tax_mode: "exclusive", tax_rate_bps: 700,
  });
  const token = await start(profile);
  const id = randomUUID();
  const path = `/sales/${id}`;
  const sale = await write(token, path + "/submit", {
    lines: [coffee(45)],
    bill_discount: { amount_minor: 45, note: "Guest discount" },
    note: "Shared order",
  });
  const parts = Array.from({ length: 45 }, (_, index) => {
    const cumulative = count => Math.floor((2 * sale.total_minor * count + 45) / 90);
    return {
      id: index === 0 ? id : randomUUID(),
      quantities: [1000],
      total_minor: cumulative(index + 1) - cumulative(index),
    };
  });
  const body = {
    expected_total_minor: sale.total_minor,
    line_keys: sale.lines.map(line => line.line_key),
    parts,
  };
  await write(token, path + "/split", {
    ...body, parts: [{ ...parts[0], quantities: [2000] }, ...parts.slice(1)],
  }, 409);
  assert.equal((await read(token, path)).lines[0].quantity, 45);
  const key = randomUUID();
  const result = await write(token, path + "/split", body, 200, key);
  assert.deepEqual(result.bill_ids, parts.map(part => part.id));
  assert.deepEqual(await write(token, path + "/split", body, 200, key), result);
  const children = await Promise.all(parts.map(part => read(token, `/sales/${part.id}`)));
  assert.equal(children.reduce((sum, bill) => sum + bill.total_minor, 0), sale.total_minor);
  assert.equal(children.reduce((sum, bill) => sum + bill.bill_discount_amount_minor, 0), 45);
  assert.ok(children.every(bill => bill.status === "submitted" &&
    bill.split_root_id === id && bill.customer_id === sale.customer_id &&
    bill.tax_rate_bps === sale.tax_rate_bps && bill.note === sale.note &&
    bill.lines[0].quantity === 1 && bill.lines[0].ordered_by === sale.lines[0].ordered_by));
  assert.ok(children.some(bill => bill.split_rounding_minor !== 0));
  await write(token, path + "/split", { restore: true }, 200);
  const restored = await read(token, path);
  assert.equal(restored.split_root_id, null);
  assert.equal(restored.total_minor, sale.total_minor);
  assert.equal(restored.lines[0].quantity, 45);
  assert.equal((await read(token, `/sales/${parts[1].id}`)).status, "cancelled");

  const nextParts = parts.map((part, index) => index === 0 ? part : { ...part, id: randomUUID() });
  await write(token, path + "/split", { ...body, parts: nextParts }, 200);
  const childPath = `/sales/${nextParts[1].id}`;
  const child = await read(token, childPath);
  const submitted = await write(token, childPath + "/submit", {
    split_root_id: id,
    expected_total_minor: child.total_minor,
    lines: child.lines.map(line => coffee(line.quantity, { line_key: line.line_key })),
  }, 200);
  await write(token, childPath + "/checkout", {
    revision: submitted.revision, split_root_id: id,
    expected_total_minor: child.total_minor, payments: [cashPayment(child.total_minor)],
  }, 200);
  await write(token, path + "/split", { restore: true }, 409);
  assert.equal((await read(token, childPath)).status, "paid");
});

test("repeat split bills stay in the same group and merge back to the original order", async () => {
  const profile = await newProfile("Repeat split", {
    table_mode: "disabled", working_day_enabled: false, cashier_shift_enabled: false,
    tax_mode: "disabled",
  });
  const token = await start(profile);
  const id = randomUUID();
  const path = bill => `/sales/${bill}`;
  const original = await write(token, path(id) + "/submit", {
    lines: [coffee(8)], bill_discount: { amount_minor: 8, note: "Guest discount" },
  });
  const half = async (bill, source, groupId, newBill = randomUUID()) => {
    const quantity = source.lines[0].quantity / 2;
    const total = source.total_minor / 2;
    const body = {
      split_root_id: groupId,
      expected_total_minor: source.total_minor,
      line_keys: source.lines.map(line => line.line_key),
      parts: [bill, newBill].map(part => ({
        id: part, quantities: [quantity * 1000], total_minor: total,
      })),
    };
    const key = randomUUID();
    const result = await write(token, path(bill) + "/split", body, 200, key);
    assert.deepEqual(result.bill_ids, [bill, newBill]);
    assert.deepEqual(await write(token, path(bill) + "/split", body, 200, key), result);
    return newBill;
  };
  const sibling = await half(id, original, null);
  const savedRoot = await read(token, path(id));
  const savedSibling = await read(token, path(sibling));
  const nextRootPart = await half(id, savedRoot, id);
  const nextSiblingPart = await half(sibling, savedSibling, id);
  const ids = [id, sibling, nextRootPart, nextSiblingPart];
  const parts = await Promise.all(ids.map(bill => read(token, path(bill))));
  assert.ok(parts.every(part => part.split_root_id === id && part.lines[0].quantity === 2));
  assert.equal(parts.reduce((sum, part) => sum + part.total_minor, 0), original.total_minor);
  assert.equal(parts.reduce((sum, part) => sum + part.bill_discount_amount_minor, 0), 8);

  await write(token, path(id) + "/split", { restore: true }, 200);
  const restored = await read(token, path(id));
  assert.deepEqual(restored.lines.map(line => line.quantity), [8]);
  assert.equal(restored.split_root_id, null);
  assert.equal(restored.total_minor, original.total_minor);
  for (const bill of ids.slice(1)) assert.equal((await read(token, path(bill))).status, "cancelled");
});

test("moves items between submitted table bills and closes an empty bill on save", async () => {
  const profile = await newProfile("Table split editor", {
    table_mode: "optional", working_day_enabled: false, cashier_shift_enabled: false,
    tax_mode: "disabled",
  });
  const token = await start(profile);
  const sourceId = randomUUID(), otherId = randomUUID(), newId = randomUUID();
  const path = id => `/sales/${id}`;
  const source = await write(token, path(sourceId) + "/submit", {
    table_id: "table-a", lines: [coffee(4)],
    bill_discount: { amount_minor: 4, note: "First discount" },
  });
  const other = await write(token, path(otherId) + "/submit", {
    table_id: "table-a", additional_table_bill: true, lines: [coffee(2)],
    bill_discount: { amount_minor: 2, note: "Second discount" },
  });
  const layout = {
    seed: randomUUID(),
    sources: [source, other].map(bill => ({
      id: bill.id, total_minor: bill.total_minor, line_keys: bill.lines.map(line => line.line_key),
    })),
    parts: [
      { id: source.id, items: [[0, 3000], [1, 2000]], total_minor: source.total_minor * .75 + other.total_minor },
      { id: other.id, items: [], total_minor: 0 },
      { id: newId, items: [[0, 1000]], total_minor: source.total_minor / 4 },
    ],
  };
  await write(token, path(sourceId) + "/split", {
    table_split: { ...layout, sources: [{ ...layout.sources[0], total_minor: 0 }, layout.sources[1]] },
  }, 409);
  assert.equal((await read(token, path(otherId))).status, "submitted");
  const key = randomUUID();
  const response = await write(token, path(sourceId) + "/split", { table_split: layout }, 200, key);
  assert.deepEqual(response.bill_ids, [sourceId, newId]);
  assert.deepEqual(await write(token, path(sourceId) + "/split", { table_split: layout }, 200, key), response);
  const current = await read(token, path(sourceId));
  const added = await read(token, path(newId));
  assert.deepEqual(current.lines.map(line => line.quantity), [3, 2]);
  assert.equal(new Set(current.lines.map(line => line.line_key)).size, 2);
  assert.equal(current.total_minor + added.total_minor, source.total_minor + other.total_minor);
  assert.equal(current.bill_discount_amount_minor + added.bill_discount_amount_minor, 6);
  assert.equal(added.table_id, "table-a");
  const closed = await read(token, path(otherId));
  assert.equal(closed.status, "cancelled");
  assert.equal(closed.lines[0].quantity, 2);

  const merged = await write(token, path(sourceId) + "/split", {
    table_split: {
      seed: randomUUID(),
      sources: [current, added].map(bill => ({
        id: bill.id, total_minor: bill.total_minor, line_keys: bill.lines.map(line => line.line_key),
      })),
      parts: [
        { id: sourceId, items: [], total_minor: 0 },
        { id: newId, items: [[0, 3000], [1, 2000], [2, 1000]], total_minor: source.total_minor + other.total_minor },
      ],
    },
  }, 409);
  assert.equal(merged.code, "SPLIT_ORIGINAL_EMPTY");
  const unchanged = await read(token, path(sourceId));
  assert.equal(unchanged.status, "submitted");
  assert.equal(unchanged.revision, current.revision);
  assert.deepEqual(unchanged.lines, current.lines);
  assert.deepEqual((await read(token, path(newId))).lines, added.lines);
});

test("store split events preserve sequence on failure and sync a repeat split after the root is paid", async () => {
  const branch = "split-store";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Split store')", branch, branch).run();
  const profile = await newProfile("Split store", {
    table_mode: "disabled", working_day_enabled: false, cashier_shift_enabled: false,
  }, branch);
  const token = await start(profile);
  const publicKey = generateKeyPairSync("ed25519").publicKey.export({ format: "jwk" }).x;
  await write(token, "/devices", {
    device_id: randomUUID(), device_name: "Split store", public_key: Buffer.from(publicKey, "base64url").toString("hex"),
  });
  const { epoch } = await write(token, "/store-authority", {});
  const context = await read(token, "/context");
  const id = randomUUID();
  const child = randomUUID();
  const later = randomUUID();
  const expected_context = { business_date: context.local_date, working_day_id: null, shift_id: null };
  const line = {
    line_key: "split-test-line", product_id: "coffee", product_name: "Coffee", price_list_id: "",
    quantity: 4, unit_price_minor: 200, base_price_override_minor: 200,
    subtotal_minor: 800, discount_minor: 0, tax_minor: 0, total_minor: 800,
  };
  const body = {
    currency: "USD", exchange_rate: "4000", tax_mode: "disabled", tax_rate_bps: 0,
    table_mode: "disabled", customer_id: "walkin_cafe", customer_name: "Walk-in",
    expected_context, lines: [line], total_minor: 800, payment_types: context.payment_types,
    receipt: { business_name: "Cafe", template: { show_tax: false }, copies: 1 },
  };
  const event = (sequence, kind, payload, resource_id = id) => ({
    epoch, sequence, kind, resource_id, occurred_at: new Date().toISOString(),
    settings: { working_day_enabled: false, cashier_shift_enabled: false }, payload,
  });
  await write(token, "/store-operations", event(1, "submit_sale", body));
  const split = {
    expected_context, expected_total_minor: 800, line_keys: [line.line_key],
    parts: [id, child].map(id => ({ id, quantities: [2000], total_minor: 400 })),
  };
  await write(token, "/store-operations", event(2, "split_bill", { ...split, expected_total_minor: 799 }), 409);
  assert.equal((await read(token, "/store-authority")).authority.last_sequence, 1);
  const result = await write(token, "/store-operations", event(2, "split_bill", split), 200);
  assert.deepEqual(result.bill_ids, [id, child]);
  const paid = await write(token, "/store-operations", event(3, "checkout", {
    ...body, split_root_id: id, total_minor: 400, payments: [cashPayment(400)],
    lines: [{ ...line, quantity: 2, subtotal_minor: 400, total_minor: 400 }],
  }));
  assert.equal(paid.status, "paid");
  assert.equal(paid.split_root_id, id);
  const repeated = await write(token, "/store-operations", event(4, "split_bill", {
    ...split,
    split_root_id: id,
    expected_total_minor: 400,
    parts: [child, later].map(id => ({ id, quantities: [1000], total_minor: 200 })),
  }, child), 200);
  assert.deepEqual(repeated.bill_ids, [child, later]);
  assert.equal((await read(token, `/sales/${id}`)).total_minor, 400);
  assert.equal((await read(token, `/sales/${later}`)).split_root_id, id);
});

test("tax rule permission defaults to owner-only for existing users", async () => {
  const profile = await newProfile("Tax permission defaults", {
    table_mode: "disabled", cashier_shift_enabled: false, working_day_enabled: false,
  });
  const owner = await start(profile);
  assert.equal((await read(owner, "/context")).operator.permissions.allow_change_tax_rule, true);
  assert.equal((await read(owner, "/context")).operator.permissions.allow_change_currency_exchange_rate, true);
  for (const role of ["manager", "editor"]) {
    const user = `tax-permission-${role}`;
    await account(user, "cafe", role);
    await prepare("INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES ('cafe',?,?)", profile.id, user).run();
    const session = await start(profile, await login(user));
    assert.equal((await read(session, "/context")).operator.permissions.allow_change_tax_rule, false);
    assert.equal((await read(session, "/context")).operator.permissions.allow_change_currency_exchange_rate, false);
    const users = await status(await request("/api/admin/users", admin), 200);
    assert.equal(users.users.find(row => row.id === user).permissions.allow_change_tax_rule, false);
  }
});

test("user list excludes all owner roles while preserving tenant roles and capacity", async () => {
  const f = await saleTypeFixture("users-without-owners");
  const coOwner = "users-without-owners-co-owner", manager = "users-without-owners-manager", editor = "users-without-owners-editor";
  await account(coOwner, f.business, "owner");
  await account(manager, f.business, "manager");
  await account(editor, f.business, "editor");
  const foreign = await saleTypeFixture("users-without-owners-foreign");
  await prepare("INSERT INTO memberships(user_id,business_id,role) VALUES (?,?,'owner')", editor, foreign.business).run();
  const listed = await status(await request("/api/admin/users", f.token), 200);
  assert.deepEqual(new Set(listed.users.map(user => user.id)), new Set([manager, editor]));
  assert.ok(listed.users.every(user => user.role !== "owner"));
  assert.equal(listed.users.find(user => user.id === editor).role, "editor");
  assert.equal(listed.capacity.current, 4);
  assert.equal(await prepare("SELECT COUNT(*) AS total FROM memberships WHERE business_id=? AND role='owner'", f.business).first("total"), 2);
  for (const owner of [f.owner, coOwner]) {
    await status(await request(`/api/admin/users/${owner}`, f.token, "PATCH", { name: "Changed owner", role: "editor" }), 403);
    await status(await request(`/api/admin/users/${owner}`, f.token, "DELETE"), 403);
  }
});

test("owners manage additional users and POS permissions take effect on existing sessions", async () => {
  const keys = [
    "allow_start_working_day","allow_close_working_day","allow_start_cashier_shift","allow_close_cashier_shift",
    "allow_change_product_price","allow_change_tax_rule","allow_change_currency_exchange_rate","allow_free_item","allow_discount_on_item","allow_discount_on_bill",
    "allow_process_payment","allow_cancel_print_bill","allow_void_bill","allow_void_closed_bill","allow_edit_closed_bill","allow_accept_payment","allow_prepare_payroll",
  ];
  const permissions = Object.fromEntries(keys.map(key => [key,false]));
  const profile = await newProfile("Permission test register", {
    table_mode:"disabled", cashier_shift_enabled:false, working_day_enabled:false,
  });
  const user = {
    name:"Managed staff",email:"managed-staff@example.test",role:"editor",username:"managed.staff",
    permissions,profile_ids:[profile.id],passwordProof:proofFor(emailFor("managed-staff")),authVersion:version,
  };
  const manage = (path="", method="GET", body, code=200, token=admin) =>
    request("/api/admin/users"+path,token,method,body).then(response=>status(response,code));
  const created = await manage("","POST",user,201);
  const records = await manage();
  const saved = records.users.find(row=>row.id===created.id);
  assert.deepEqual(saved.permissions,permissions);
  assert.deepEqual(saved.profile_ids,[profile.id]);
  assert.equal(saved.username,"managed.staff");
  assert.equal(saved.password_hash,undefined);
  const grant = await prepare("SELECT id FROM pos_device_credentials WHERE user_id=?",created.id).first();
  assert.equal(grant,null);
  await manage("","POST",user,409);
  const session = await start(profile,await login("managed-staff"));
  await manage("","GET",undefined,401,session);
  const memberAdmin = (await status(await request("/api/auth/login",null,"POST",{
    email:user.email,passwordProof:user.passwordProof,authVersion:version,
  }),200)).token;
  await manage("","GET",undefined,403,memberAdmin);
  const access = await status(await request("/api/admin/workspace-access",memberAdmin),200);
  assert.equal(access.accessibleControlPages.includes("users"),false);
  const update = changes => manage("/"+created.id,"PATCH",{
    name:user.name,role:"editor",username:user.username,profile_ids:[profile.id],permissions:{...permissions,...changes},
  });
  assert.deepEqual((await read(session,"/context")).operator.permissions,permissions);
  await update({allow_void_bill:true,allow_void_closed_bill:true,allow_edit_closed_bill:true,allow_accept_payment:true,allow_change_tax_rule:true,allow_change_currency_exchange_rate:true});
  const corrected=(await manage()).users.find(row=>row.id===created.id).permissions;
  assert.equal(corrected.allow_void_bill,true);
  assert.equal(corrected.allow_void_closed_bill,true);
  assert.equal(corrected.allow_edit_closed_bill,true);
  assert.equal(corrected.allow_accept_payment,true);
  assert.equal(corrected.allow_change_tax_rule,true);
  assert.equal((await read(session,"/context")).operator.permissions.allow_change_tax_rule,true);
  const stored=JSON.parse(await prepare("SELECT permissions FROM users WHERE id=?",created.id).first("permissions"));
  assert.equal(stored.allow_void_bill,true);
  assert.equal(stored.allow_void_closed_bill,true);
  assert.equal(stored.allow_edit_closed_bill,true);
  assert.equal(stored.allow_accept_payment,true);
  assert.equal(stored.allow_change_tax_rule,true);
  const {allow_void_bill,allow_void_closed_bill,allow_edit_closed_bill,allow_accept_payment,allow_change_tax_rule,allow_change_currency_exchange_rate,...legacyPermissions}=permissions;
  await manage("/"+created.id,"PATCH",{
    name:user.name,role:"editor",username:user.username,profile_ids:[profile.id],permissions:legacyPermissions,
  });
  const preserved=(await manage()).users.find(row=>row.id===created.id).permissions;
  assert.equal(preserved.allow_void_bill,true);
  assert.equal(preserved.allow_void_closed_bill,true);
  assert.equal(preserved.allow_edit_closed_bill,true);
  assert.equal(preserved.allow_accept_payment,true);
  assert.equal(preserved.allow_change_tax_rule,true);
  assert.equal(preserved.allow_change_currency_exchange_rate,true);
  assert.equal((await read(session,"/context")).operator.permissions.allow_change_tax_rule,true);
  await manage("/"+created.id,"PATCH",{...user,permissions:{...permissions,allow_void_bill:"yes"}},400);
  for (const value of ["true", 1, null]) {
    await manage("/"+created.id,"PATCH",{...user,permissions:{...permissions,allow_change_tax_rule:value}},400);
    await manage("/"+created.id,"PATCH",{...user,permissions:{...permissions,allow_change_currency_exchange_rate:value}},400);
  }
  for (const value of ["true",1,null]) await manage("/"+created.id,"PATCH",{...user,permissions:{...permissions,allow_void_closed_bill:value}},400);
  await update({});
  assert.equal((await read(session,"/context")).operator.permissions.allow_change_tax_rule,false);

  for(const line of [
    coffee(1,{base_price_override_minor:150}),
    coffee(1,{is_free:true}),
    coffee(1,{discount_minor:50}),
  ]) {
    const denied=await write(session,"/sales",{lines:[line]},403);
    assert.equal(denied.code,"PERMISSION_DENIED");
  }
  const sale=await write(session,"/sales",{lines:[coffee()]});
  const bill=await write(session,"/sales/"+sale.id+"/request-bill",{revision:sale.revision},200);
  assert.equal(bill.status,"bill_requested");
  assert.equal(bill.lines[0].status,"submitted");
  await write(session,"/sales/"+sale.id,{revision:bill.revision,lines:[coffee(2)]},409,randomUUID(),"PATCH");
  const unlockDenied=await write(session,"/sales/"+sale.id+"/cancel-print-bill",{revision:bill.revision},403);
  assert.equal(unlockDenied.code,"PERMISSION_DENIED");
  await update({allow_cancel_print_bill:true});
  const unlocked=await write(session,"/sales/"+sale.id+"/cancel-print-bill",{revision:bill.revision},200);
  assert.equal(unlocked.status,"submitted");
  await write(session,"/sales/"+sale.id+"/checkout",{
    revision:unlocked.revision,expected_total_minor:unlocked.total_minor,payments:[cashPayment(unlocked.total_minor)],
  },403);
  await update({allow_cancel_print_bill:true,allow_process_payment:true});
  const paid=await write(session,"/sales/"+sale.id+"/checkout",{
    revision:unlocked.revision,expected_total_minor:unlocked.total_minor,payments:[cashPayment(unlocked.total_minor)],
  },200);
  assert.equal(paid.status,"paid");

  const next=await write(session,"/sales",{lines:[coffee()]});
  const requested=await write(session,"/sales/"+next.id+"/request-bill",{revision:next.revision},200);
  const settlement=await write(session,"/sales/"+next.id+"/checkout",{
    revision:requested.revision,expected_total_minor:requested.total_minor,payments:[cashPayment(requested.total_minor)],
  },200);
  assert.equal(settlement.status,"paid");
  await manage("/owner","PATCH",{...user,permissions},403);
  await manage("/stranger","PATCH",{...user,permissions},404);
  await manage("/"+created.id,"DELETE");
  await read(session,"/context",401);
});

test("explicit working day and shift grants allow staff to operate without manager access",async()=>{
  const profile=await newProfile("Delegated operations",{working_day_enabled:true,cashier_shift_enabled:true,table_mode:"disabled"});
  const fields={
    name:"Shift staff",email:"shift-staff@example.test",role:"editor",username:"",
    profile_ids:[profile.id],
    permissions:Object.fromEntries([
      "allow_start_working_day","allow_close_working_day","allow_start_cashier_shift","allow_close_cashier_shift",
      "allow_change_product_price","allow_free_item","allow_discount_on_item","allow_discount_on_bill",
      "allow_process_payment","allow_cancel_print_bill",
    ].map(key=>[key,false])),
    passwordProof:proofFor(emailFor("shift-staff")),authVersion:version,
  };
  const created=await status(await request("/api/admin/users",admin,"POST",fields),201);
  const token=await start(profile,await login("shift-staff"));
  assert.equal((await read(token,"/context")).operator.permissions.allow_change_tax_rule,false);
  const stored=JSON.parse(await prepare("SELECT permissions FROM users WHERE id=?",created.id).first("permissions"));
  assert.equal(stored.allow_change_tax_rule,false);
  await write(token,"/working-days",{},403);
  await status(await request("/api/admin/users/"+created.id,admin,"PATCH",{
    ...fields, passwordProof:undefined,
    permissions:{...fields.permissions,allow_start_working_day:true,allow_close_working_day:true,
      allow_start_cashier_shift:true,allow_close_cashier_shift:true},
  }),200);
  const day=await write(token,"/working-days",{});
  const shift=await write(token,"/cashier-shifts",{});
  const preview=await reconciliation(token,shift);
  await closeShift(token,shift,{...preview, counts:preview.counts.map(row=>({...row,expected_minor:0}))});
  await write(token,"/working-days/"+day.id+"/close",{},200);
});

test("store imports lock requested bills, preserve their quote, and support Cancel Print Bill", async () => {
  const branch="bill-lock-store";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Bill lock store')",branch,branch).run();
  const profile=await newProfile("Bill lock store",{table_mode:"disabled",working_day_enabled:false,cashier_shift_enabled:false},branch);
  const token=await start(profile);
  const key=generateKeyPairSync("ed25519").publicKey.export({format:"jwk"}).x;
  await write(token,"/devices",{device_id:randomUUID(),device_name:"Bill lock store",public_key:Buffer.from(key,"base64url").toString("hex")});
  const {epoch}=await write(token,"/store-authority",{});
  const context=await read(token,"/context");
  const id=randomUUID();
  const payload={
    currency:"USD",exchange_rate:"4000",tax_mode:"disabled",tax_rate_bps:0,
    table_mode:"disabled",customer_id:"walkin_cafe",customer_name:"Walk-in",
    expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null},
    lines:[{line_key:"locked-line",product_id:"coffee",product_name:"Coffee",price_list_id:"",
      quantity:1,unit_price_minor:200,base_price_override_minor:200,
      subtotal_minor:200,discount_minor:0,tax_minor:0,total_minor:200}],
    total_minor:200,request_bill:true,payment_types:context.payment_types,
    receipt:{business_name:"Cafe",template:{show_tax:false},copies:1},
  };
  const event=(sequence,kind,body=payload)=>({epoch,sequence,kind,resource_id:id,
    occurred_at:new Date().toISOString(),
    settings:{working_day_enabled:false,cashier_shift_enabled:false},payload:body});
  const requested=await write(token,"/store-operations",event(1,"submit_sale"));
  assert.equal(requested.status,"bill_requested");
  const changed=await write(token,"/store-operations",event(2,"checkout",{...payload,note:"Changed after print",payments:[cashPayment(200)]}),409);
  assert.equal(changed.code,"BILL_REQUESTED");
  assert.equal((await read(token,"/store-authority")).authority.last_sequence,1);
  const unlocked=await write(token,"/store-operations",event(2,"cancel_print_bill",{}),200);
  assert.equal(unlocked.status,"submitted");
  assert.equal((await write(token,"/store-operations",event(3,"submit_sale"))).status,"bill_requested");
  const customer=await adminWrite("/customers","POST",{name:"Assigned after print"});
  const paid=await write(token,"/store-operations",event(4,"checkout",{
    ...payload,customer_id:customer.id,customer_name:customer.name,payments:[cashPayment(200)],
  }));
  assert.equal(paid.customer_id,customer.id);
  assert.equal(paid.customer_name,customer.name);
  assert.equal(paid.status,"paid");
  assert.equal(paid.lines[0].base_price_override_minor,200);
});

test("store checkout accepts omitted zero discount on an unchanged voided line", async () => {
  const branch="bill-lock-void-discount";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Bill lock void discount')",branch,branch).run();
  const profile=await newProfile("Bill lock void discount",{table_mode:"disabled",working_day_enabled:false,cashier_shift_enabled:false},branch);
  const token=await start(profile);
  const key=generateKeyPairSync("ed25519").publicKey.export({format:"jwk"}).x;
  await write(token,"/devices",{device_id:randomUUID(),device_name:"Bill lock void discount",public_key:Buffer.from(key,"base64url").toString("hex")});
  const {epoch}=await write(token,"/store-authority",{});
  const context=await read(token,"/context");
  const id=randomUUID();
  const line=(line_key)=>({line_key,product_id:"coffee",product_name:"Coffee",price_list_id:"",
    quantity:1,unit_price_minor:200,base_price_override_minor:200,
    subtotal_minor:200,discount_minor:0,tax_minor:0,total_minor:200});
  const payload={
    currency:"USD",exchange_rate:"4000",tax_mode:"disabled",tax_rate_bps:0,
    table_mode:"disabled",customer_id:"walkin_cafe",customer_name:"Walk-in",
    expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null},
    lines:[line("kept-line"),line("removed-line")],
    total_minor:400,payment_types:context.payment_types,
    receipt:{business_name:"Cafe",template:{show_tax:false},copies:1},
  };
  const event=(sequence,kind,body)=>({epoch,sequence,kind,resource_id:id,
    occurred_at:new Date().toISOString(),
    settings:{working_day_enabled:false,cashier_shift_enabled:false},payload:body});
  const submitted=await write(token,"/store-operations",event(1,"submit_sale",payload));
  assert.equal(submitted.status,"submitted");

  const voidLine={line_key:"removed-line",source_line_key:"removed-line",quantity:1,void_reason:"No longer needed"};
  const requested=await write(token,"/store-operations",event(2,"submit_sale",{
    ...payload,lines:[line("kept-line")],total_minor:200,request_bill:true,voided_lines:[voidLine],
  }));
  assert.equal(requested.status,"bill_requested");

  const checkout=await write(token,"/store-operations",event(3,"checkout",{
    ...payload,lines:[line("kept-line")],total_minor:200,voided_lines:[voidLine],
    payments:[cashPayment(200)],
  }));
  assert.equal(checkout.status,"paid");
  assert.equal(checkout.total_minor,200);
  assert.equal(checkout.voided_lines[0].void_reason,"No longer needed");
});

test("POS profiles use an existing default price list and preserve saved bill prices", async () => {
  const previous = await prepare("SELECT pricing_mode,default_price_list_id FROM businesses WHERE id='cafe'").first();
  const existingNormal = await prepare("SELECT id FROM price_lists WHERE business_id='cafe' AND is_normal=1").first("id");
  const normal = existingNormal ?? "profile-rule-normal";
  if (!existingNormal) await prepare("INSERT INTO price_lists(id,business_id,name,is_normal) VALUES (?,'cafe','Normal Rate',1)",normal).run();
  const picked="profile-rule-happy", scheduled="profile-rule-scheduled", foreign="profile-rule-other";
  await db.batch([
    prepare("INSERT INTO price_lists(id,business_id,name) VALUES (?,'cafe','Profile Happy Hour'),(?,'other','Other business price rule')",picked,foreign),
    prepare("INSERT INTO price_lists(id,business_id,name,schedule_enabled,schedule_start_local,schedule_end_local) VALUES (?,'cafe','Business scheduled rate',1,'2000-01-01T00:00','2999-01-01T00:00')",scheduled),
    prepare("INSERT OR REPLACE INTO product_prices(business_id,price_list_id,product_id,target_key,price_amount) VALUES ('cafe',?,'coffee','base',1.75),('cafe',?,'coffee','base',2.25)",picked,scheduled),
    prepare("UPDATE businesses SET pricing_mode='automatic',default_price_list_id=? WHERE id='cafe'",normal),
  ]);
  try {
    const options=await adminWrite("/profile-options","GET",undefined,200);
    assert.ok(options.price_lists.some(list=>list.id===picked));
    assert.equal(options.price_lists.some(list=>list.id===foreign),false);
    const profile=await newProfile("Profile price rule",{table_mode:"disabled",default_price_list_id:picked});
    const inherited=await newProfile("Business price rule",{table_mode:"disabled"});
    const token=await start(profile), otherToken=await start(inherited);
    assert.equal(profile.config.default_price_list_id,picked);
    assert.equal(inherited.config.default_price_list_id,null);
    const catalog=await read(token,"/catalog");
    assert.equal(catalog.price_list_id,picked);
    assert.equal(catalog.products.find(p=>p.id==="coffee").price_minor,175);
    assert.equal(catalog.products.find(p=>p.id==="food-product").price_minor,100);
    assert.equal((await read(otherToken,"/catalog")).price_list_id,scheduled);
    assert.equal((await read(otherToken,"/catalog")).products.find(p=>p.id==="coffee").price_minor,225);
    const bill=await write(token,"/sales",{lines:[coffee()]});
    assert.equal(bill.lines[0].unit_price_minor,175);
    assert.equal(bill.lines[0].price_list_id,picked);
    const pending=await adminWrite("/profiles/"+profile.id,"PATCH",{
      config:profileConfig({table_mode:"disabled",default_price_list_id:normal}),
    },200);
    assert.equal(pending.config.default_price_list_id,picked);
    assert.equal(pending.pending_config.default_price_list_id,normal);
    assert.equal((await read(token,"/catalog")).price_list_id,picked);
    const paid=await write(token,"/sales/"+bill.id+"/checkout",{
      revision:bill.revision,expected_total_minor:bill.total_minor,payments:[cashPayment(bill.total_minor)],
    },200);
    assert.equal(paid.lines[0].unit_price_minor,175);
    const active=await adminWrite("/profiles/"+profile.id,"GET",undefined,200);
    assert.equal(active.config.default_price_list_id,normal);
    assert.equal(active.pending_config,null);
    assert.equal((await read(token,"/catalog")).price_list_id,normal);
    const preserved=await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({table_mode:"disabled"})},200);
    assert.equal(preserved.config.default_price_list_id,normal);
    await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({default_price_list_id:foreign})},400);
    await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({default_price_list_id:"missing-price-rule"})},400);
    await prepare("UPDATE price_lists SET is_archived=1 WHERE id=?",picked).run();
    await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({default_price_list_id:picked})},400);
    assert.equal((await adminWrite("/profile-options","GET",undefined,200)).price_lists.some(list=>list.id===picked),false);
    const cleared=await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({table_mode:"disabled",default_price_list_id:null})},200);
    assert.equal(cleared.config.default_price_list_id,null);
    assert.equal((await read(token,"/catalog")).price_list_id,scheduled);
    assert.equal((await read(otherToken,"/catalog")).price_list_id,scheduled);
    assert.deepEqual(await prepare("SELECT pricing_mode,default_price_list_id FROM businesses WHERE id='cafe'").first(),
      {pricing_mode:"automatic",default_price_list_id:normal});
  } finally {
    await prepare("UPDATE businesses SET pricing_mode=?,default_price_list_id=? WHERE id='cafe'",previous.pricing_mode,previous.default_price_list_id).run();
    await prepare("DELETE FROM price_lists WHERE id IN (?,?,?)",picked,scheduled,foreign).run();
    if (!existingNormal) await prepare("DELETE FROM price_lists WHERE id=?",normal).run();
  }
});

test("POS profile Accept Online Order defaults off and round trips through APIs", async () => {
  const flag = "accept_online_order";
  const config = { table_mode: "disabled", cashier_shift_enabled: true };
  const profile = await newProfile("Online order setting", config);
  assert.equal(profile.config[flag], false);
  await prepare("UPDATE pos_profiles SET config_json=json_remove(config_json,'$.accept_online_order') WHERE id=?", profile.id).run();
  const token = await start(profile);
  assert.equal((await read(token, "/context")).profile.config[flag], false);
  assert.equal((await adminWrite("/profiles/" + profile.id, "PATCH", {
    config: profileConfig({ ...config, [flag]: true }),
  }, 200)).config[flag], true);
  assert.equal((await read(token, "/context")).profile.config[flag], true);
  assert.equal((await listedProfile(profile.id)).config[flag], true);
  const preserved = await adminWrite("/profiles/" + profile.id, "PATCH", {
    config: profileConfig(config),
  }, 200);
  assert.equal(preserved.config[flag], true);
  for (const invalid of ["true", 1, null]) {
    await adminWrite("/profiles/" + profile.id, "PATCH", {
      config: profileConfig({ ...config, [flag]: invalid }),
    }, 400);
  }
  const shift = await write(token, "/cashier-shifts", {
    opening_cash: [{ payment_type_id: cash, currency: "USD", amount_minor: 1000 }],
  });
  const pending = await adminWrite("/profiles/" + profile.id, "PATCH", {
    config: profileConfig({ ...config, [flag]: false }),
  }, 200);
  assert.equal(pending.config[flag], true);
  assert.equal(pending.pending_config[flag], false);
  assert.equal((await read(token, "/context")).profile.config[flag], false);
  assert.equal((await listedProfile(profile.id)).config[flag], false);
  const pendingPreserved = await adminWrite("/profiles/" + profile.id, "PATCH", {
    config: profileConfig(config),
  }, 200);
  assert.equal(pendingPreserved.pending_config[flag], false);
  await closeShift(token, shift, await reconciliation(token, shift));
  assert.equal((await read(token, "/context")).profile.config[flag], false);
  const saved = await status(await request(setup + "/profiles/" + profile.id, admin), 200);
  assert.equal(saved.config[flag], false);
  assert.equal(saved.pending_config, null);
});

test("Accept Online Order becomes visible during an open shift without promoting accounting settings", async () => {
  const config = {table_mode:'disabled',cashier_shift_enabled:true,accept_online_order:false};
  const profile = await newProfile('Online orders during shift',config);
  const token = await start(profile);
  const shift = await write(token,'/cashier-shifts',{
    opening_cash:[{payment_type_id:cash,currency:'USD',amount_minor:1000}],
  });
  const saved = await adminWrite('/profiles/'+profile.id,'PATCH',{
    config:profileConfig({...config,table_mode:'optional',accept_online_order:true}),
  },200);
  assert.equal(saved.config.accept_online_order,false);
  assert.equal(saved.pending_config.accept_online_order,true);
  const context = await read(token,'/context');
  assert.equal(context.profile.config.accept_online_order,true);
  assert.equal(context.profile.config.table_mode,'disabled');
  assert.equal(context.cashier_shift.id,shift.id);
  assert.equal((await listedProfile(profile.id)).config.accept_online_order,true);
  await closeShift(token,shift,await reconciliation(token,shift));
});

test("POS profile cash float closing amount visibility defaults safely and round trips through APIs", async () => {
  const flag = "show_cash_float_closing_amount";
  const legacy = await newProfile("Legacy closing amount", { table_mode: "disabled" });
  assert.equal(legacy.config[flag], true);
  await prepare("UPDATE pos_profiles SET config_json=json_remove(config_json,'$.show_cash_float_closing_amount') WHERE id=?", legacy.id).run();
  const legacyToken = await start(legacy);
  assert.equal((await read(legacyToken, "/context")).profile.config[flag], true);
  const legacyAdmin = await status(await request(setup + "/profiles/" + legacy.id, admin), 200);
  assert.equal(legacyAdmin.config[flag], true);

  const hidden = await newProfile("Hidden closing amount", {
    table_mode: "disabled", cashier_shift_enabled: true, [flag]: false,
  });
  const token = await start(hidden);
  assert.equal(hidden.config[flag], false);
  assert.equal((await read(token, "/context")).profile.config[flag], false);
  // Earlier tests create enough profiles to span multiple discovery pages.
  const listed = [];
  for (let page = 1; ; page++) {
    const result = await read(discovery, "/profiles?page_size=100&page=" + page);
    listed.push(...result.profiles);
    if (!result.has_more) break;
  }
  assert.equal(listed.find(row => row.id === hidden.id).config[flag], false);
  assert.equal(listed.find(row => row.id === legacy.id).config[flag], true);

  const config = { table_mode: "disabled", cashier_shift_enabled: true };
  const preserved = await adminWrite("/profiles/" + hidden.id, "PATCH", {
    config: profileConfig(config),
  }, 200);
  assert.equal(preserved.config[flag], false, "Older clients must preserve a saved hidden setting");
  for (const invalid of ["false", 0, null]) {
    await adminWrite("/profiles/" + hidden.id, "PATCH", {
      config: profileConfig({ ...config, [flag]: invalid }),
    }, 400);
  }
  assert.equal((await read(token, "/context")).profile.config[flag], false);

  const shift = await write(token, "/cashier-shifts", {
    opening_cash: [{ payment_type_id: cash, currency: "USD", amount_minor: 1000 }],
  });
  const pending = await adminWrite("/profiles/" + hidden.id, "PATCH", {
    config: profileConfig({ ...config, [flag]: true }),
  }, 200);
  assert.equal(pending.config[flag], false);
  assert.equal(pending.pending_config[flag], true);
  const pendingPreserved = await adminWrite("/profiles/" + hidden.id, "PATCH", {
    config: profileConfig(config),
  }, 200);
  assert.equal(pendingPreserved.pending_config[flag], true);
  const counts = await reconciliation(token, shift);
  assert.equal(counts.counts.find(row => row.payment_type_id === cash).expected_minor, 1000);
  await closeShift(token, shift, counts);
  assert.equal((await read(token, "/context")).profile.config[flag], true);
  const saved = await status(await request(setup + "/profiles/" + hidden.id, admin), 200);
  assert.equal(saved.config[flag], true);
  assert.equal(saved.pending_config, null);
});

test("cashier closing preview follows the profile and closing notes survive close and reopen", async () => {
  const profile = await newProfile("Visible shift close", {
    working_day_enabled: false, cashier_shift_enabled: true, show_cash_float_closing_amount: true,
  });
  await adminWrite('/profiles/' + profile.id + '/grants', 'PUT', {user_ids: ['cashier']}, 200);
  const manager = await start(profile);
  const cashier = await start(profile, await login('cashier'));
  const shift = await write(cashier, '/cashier-shifts', {
    note: 'Opening float checked', opening_cash: [cashPayment(1000)],
  });
  const preview = await reconciliation(cashier, shift);
  const cashRow = preview.counts.find(row => row.payment_type_id === cash);
  assert.equal(cashRow.opening_minor, 1000);
  assert.equal(cashRow.expected_minor, 1000);
  const input = {activity_revision: preview.activity_revision, counts: preview.counts.map(row => ({
    payment_type_id: row.payment_type_id, currency: row.currency,
    declared_minor: row.payment_type_id === cash ? 950 : 0,
    note: row.payment_type_id === cash ? '  Short by 0.50  ' : null,
  }))};
  const route = '/cashier-shifts/' + shift.id;
  await write(cashier, route + '/close', {...input, counts: input.counts.map(row => ({...row, note: 'x'.repeat(501)}))}, 400);
  const closed = await write(cashier, route + '/close', input, 200);
  assert.equal(closed.note, 'Opening float checked');
  assert.equal(closed.closing_counts.find(row => row.payment_type_id === cash).note, 'Short by 0.50');
  assert.equal(closed.closing_counts.find(row => row.payment_type_id === cash).variance_minor, -50);
  assert.equal((await read(cashier, route + '/summary')).closing_counts.find(row => row.payment_type_id === cash).note, 'Short by 0.50');
  const reopened = await write(manager, route + '/reopen', {reason: 'Recount'}, 200);
  assert.deepEqual(reopened.closing_counts, []);
  assert.equal(JSON.parse(await prepare('SELECT previous_counts_json FROM cashier_shift_reopens WHERE shift_id=?', shift.id).first('previous_counts_json')).find(row => row.payment_type_id === cash).note, 'Short by 0.50');
  await closeShift(manager, shift, await reconciliation(manager, shift));
});

test("closing count variance notes are required at close and retained in reports and reopened history", async () => {
  const branch = "variance-notes-branch";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Variance notes')", branch, branch).run();
  const profile = await newProfile("Variance reasons", {
    table_mode: "disabled", working_day_enabled: true, cashier_shift_enabled: true,
  }, branch);
  const token = await start(profile);
  const day = await write(token, "/working-days", {});
  const shift = await write(token, "/cashier-shifts", { opening_cash: [cashPayment(1000)] });
  const path = `/cashier-shifts/${shift.id}`;
  const preview = await reconciliation(token, shift);
  const counts = preview.counts.map(row => ({
    payment_type_id: row.payment_type_id, currency: row.currency,
    declared_minor: row.expected_minor + (row.payment_type_id === cash ? -100 : row.payment_type_id === cashKHR ? 200 : 0),
  }));
  const body = { activity_revision: preview.activity_revision, counts };
  const review = await write(token, path + "/reconciliation", body, 200);
  assert.equal(review.counts.find(row => row.payment_type_id === cash).variance_minor, -100);
  assert.equal(review.counts.find(row => row.payment_type_id === cashKHR).variance_minor, 200);
  assert.ok(review.counts.every(row => row.note === null));
  const missing = await write(token, path + "/close", body, 400);
  assert.match(missing.error, /note.*variance/i);
  assert.equal((await read(token, path)).closed_at, null);
  assert.equal((await read(token, path)).closing_counts.length, 0);

  const reasons = counts.map(row => ({ ...row, note: row.payment_type_id === cash
    ? "  Cash shortage after recount  " : row.payment_type_id === cashKHR
      ? "  Extra change found in drawer  " : "  Terminal checked  " }));
  const incomplete = reasons.map(row => ({ ...row, note: row.payment_type_id === cashKHR ? null : row.note }));
  const missingKHR = await write(token, path + "/close", { ...body, counts: incomplete }, 400);
  assert.match(missingKHR.error, /KHR/);
  for (const note of [null, "", "   ", 123, {}, "x".repeat(501)]) {
    await write(token, path + "/close", {
      ...body, counts: reasons.map(row => ({ ...row, note: row.payment_type_id === cash ? note : row.note })),
    }, 400);
  }
  await write(token, path + "/close", { ...body,
    counts: incomplete.map(row => ({ ...row, expected_minor: row.declared_minor })),
  }, 400);
  const key = randomUUID();
  const valid = { ...body, counts: reasons };
  const closed = await write(token, path + "/close", valid, 200, key);
  assert.deepEqual(await write(token, path + "/close", valid, 200, key), closed);
  const reason = "Cash shortage after recount";
  const rowForCash = rows => rows.find(row => row.payment_type_id === cash);
  assert.equal(rowForCash(closed.closing_counts).note, reason);
  assert.equal(rowForCash((await reconciliation(token, shift)).counts).note, reason);
  assert.equal(rowForCash((await read(token, path + "/summary")).closing_counts).note, reason);
  const daySummary = await read(token, `/working-days/${day.id}/summary`);
  assert.equal(rowForCash(daySummary.discrepancies).note, reason);
  const readAudit = async () => {
    const audit = await adminWrite("/shift-audit?page_size=100", "GET", undefined, 200);
    return audit.events.filter(row => row.action === "close_shift" && row.reference === shift.id);
  };
  assert.equal(rowForCash(JSON.parse((await readAudit())[0].counts_json)).note, reason);
  await write(token, path + "/reopen", { reason: "Verify variance" }, 200);
  const snapshot = await prepare("SELECT previous_counts_json FROM cashier_shift_reopens WHERE shift_id=?", shift.id).first("previous_counts_json");
  assert.equal(rowForCash(JSON.parse(snapshot)).note, reason);
  assert.equal(rowForCash(JSON.parse((await readAudit())[0].counts_json)).note, reason);
  const fresh = await reconciliation(token, shift);
  const reclosed = await write(token, path + "/close", {
    activity_revision: fresh.activity_revision,
    counts: fresh.counts.map(row => ({ payment_type_id: row.payment_type_id, currency: row.currency,
      declared_minor: row.expected_minor, ...(row.payment_type_id === cash ? { note: "Recount matches" } : {}),
    })),
  }, 200);
  assert.equal(rowForCash(reclosed.closing_counts).note, "Recount matches");
  assert.ok(reclosed.closing_counts.filter(row => row.payment_type_id !== cash).every(row => row.note === null));
  await write(token, `/working-days/${day.id}/close`, {}, 200);
});

test("offline shift closing validates and preserves each variance note", async () => {
  const branch = "variance-notes-offline";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Offline variance')", branch, branch).run();
  const profile = await newProfile("Offline variance reasons", {
    table_mode: "disabled", working_day_enabled: false, cashier_shift_enabled: true,
  }, branch);
  const token = await start(profile);
  const { publicKey } = generateKeyPairSync("ed25519");
  await write(token, "/devices", { device_id: randomUUID(), device_name: "Variance test",
    public_key: Buffer.from(publicKey.export({ format: "jwk" }).x, "base64url").toString("hex"),
  });
  const { epoch } = await write(token, "/store-authority", {});
  const id = randomUUID();
  const settings = { working_day_enabled: false, cashier_shift_enabled: true };
  const event = { epoch, resource_id: id, settings, occurred_at: new Date().toISOString() };
  const paymentTypes = (await read(token, "/context")).payment_types;
  const shift = await write(token, "/store-operations", { ...event, sequence: 1, kind: "open_shift",
    payload: { opening_cash: [cashPayment(1000)], payment_types: paymentTypes, base_currency: "USD", exchange_rate: "4000" },
  });
  const preview = await reconciliation(token, shift);
  const counts = preview.counts.map(row => ({ payment_type_id: row.payment_type_id, currency: row.currency,
    expected_minor: row.expected_minor, declared_minor: row.expected_minor - (row.payment_type_id === cash ? 100 : 0),
  }));
  const payload = { activity_revision: preview.activity_revision, counts };
  const close = { ...event, sequence: 2, kind: "close_shift", payload };
  await write(token, "/store-operations", close, 400);
  assert.equal((await read(token, "/store-authority")).authority.last_sequence, 1);
  const closed = await write(token, "/store-operations", { ...close, payload: { ...payload,
    counts: counts.map(row => ({ ...row, ...(row.payment_type_id === cash ? { note: "Offline cash shortage" } : {}) })),
  } }, 200);
  assert.equal(closed.closing_counts.find(row => row.payment_type_id === cash).note, "Offline cash shortage");
  assert.equal((await read(token, "/store-authority")).authority.last_sequence, 2);
});

test("shared closing note populates variance reasons without overriding row notes", async () => {
  const profile = await newProfile("Shared variance reason", {table_mode: "disabled", cashier_shift_enabled: true});
  const token = await start(profile);
  const shift = await write(token, "/cashier-shifts", {opening_cash: [cashPayment(1000)]});
  const preview = await reconciliation(token, shift);
  const counts = preview.counts.map(row => ({ payment_type_id: row.payment_type_id, currency: row.currency,
    declared_minor: row.expected_minor + (row.payment_type_id === cash ? -100 : row.payment_type_id === cashKHR ? 200 : 0),
    ...(row.payment_type_id === cash ? {note: "Specific USD shortage"} : {}),
  }));
  const input = {activity_revision: preview.activity_revision, counts};
  await write(token, `/cashier-shifts/${shift.id}/close`, {...input, closing_note: 123}, 400);
  const closed = await write(token, `/cashier-shifts/${shift.id}/close`, {...input, closing_note: "  Shared recount reason  "}, 200);
  assert.equal(closed.closing_counts.find(row => row.payment_type_id === cash).note, "Specific USD shortage");
  assert.equal(closed.closing_counts.find(row => row.payment_type_id === cashKHR).note, "Shared recount reason");
  assert.ok(closed.closing_counts.filter(row => row.variance_minor === 0).every(row => row.note === null));
});

test("per-payment customer requirements preserve saved flags and reject Walk-in settlement", async () => {
  const account = await adminWrite("/payment-types", "POST", {
    name: "Account with customer", payment_type_group: "On Account", currency: "USD",
  });
  const customer = await adminWrite("/customers", "POST", {name: "Selected customer"});
  const payments = [
    {id: cash, currency: "USD", allow_cash_float: false},
    {id: account.id, currency: "USD", allow_cash_float: false, require_customer: true},
  ];
  const settings = {table_mode: "disabled", payment_types: payments};
  const profile = await newProfile("Customer required on account", settings);
  const token = await start(profile);
  const context = await read(token, "/context");
  assert.equal(context.payment_types.find(row => row.id === account.id).require_customer, true);
  assert.equal(context.payment_types.find(row => row.id === cash).require_customer, false);
  assert.equal(context.profile.config.payment_types.find(row => row.id === account.id).require_customer, true);
  const legacy = payments.map(({require_customer, ...row}) => row);
  const saved = await adminWrite("/profiles/" + profile.id, "PATCH", {config: profileConfig({...settings, payment_types: legacy})}, 200);
  assert.equal(saved.config.payment_types.find(row => row.id === account.id).require_customer, true);
  for (const value of ["true", 1, null]) {
    await adminWrite("/profiles/" + profile.id, "PATCH", {config: profileConfig({...settings,
      payment_types: payments.map(row => row.id === account.id ? {...row,require_customer:value} : row),
    })}, 400);
  }
  const walkin = await write(token, "/sales", {lines:[coffee()]});
  const checkout = (bill, entries) => ({revision:bill.revision,expected_total_minor:bill.total_minor,payments:entries});
  const requiredTender = bill => cashPayment(bill.total_minor,"USD",{payment_type_id:account.id});
  const missing = await write(token, "/sales/" + walkin.id + "/checkout", checkout(walkin,[requiredTender(walkin)]),400);
  assert.match(missing.error,/Select a customer/);
  assert.equal((await read(token,"/sales/"+walkin.id)).status,"open");
  await write(token,"/sales/"+walkin.id+"/checkout",checkout(walkin,[cashPayment(walkin.total_minor)]),200);
  const mixed = await write(token,"/sales",{lines:[coffee()]});
  const half = Math.floor(mixed.total_minor/2);
  await write(token,"/sales/"+mixed.id+"/checkout",checkout(mixed,[cashPayment(half),cashPayment(mixed.total_minor-half,"USD",{payment_type_id:account.id})]),400);
  await write(token,"/sales/"+mixed.id+"/cancel",{revision:mixed.revision,reason:"Customer needed"},200);
  const named = await write(token,"/sales",{lines:[coffee()],customer_id:customer.id});
  const paid = await write(token,"/sales/"+named.id+"/checkout",checkout(named,[requiredTender(named)]),200);
  assert.equal(paid.status,"paid");
  const draft = await write(token,"/sales",{lines:[coffee()]});
  const printed = await write(token,`/sales/${draft.id}/request-bill`,{revision:draft.revision},200);
  const settled = await write(token,`/sales/${printed.id}/checkout`,{
    ...checkout(printed,[requiredTender(printed)]),customer_id:customer.id,
  },200);
  assert.equal(settled.customer_id,customer.id);
  assert.equal(settled.customer_name,"Selected customer");
  assert.equal(settled.total_minor,printed.total_minor);
  const disabled = await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({...settings,
    payment_types:payments.map(row=>({...row,require_customer:false})),
  })},200);
  assert.equal(disabled.config.payment_types.find(row=>row.id===account.id).require_customer,false);
  const optional = await write(token,"/sales",{lines:[coffee()]});
  assert.equal((await write(token,"/sales/"+optional.id+"/checkout",checkout(optional,[requiredTender(optional)]),200)).status,"paid");
});

test("profile saves omit retired receipt assets while payment requirements are queued", async () => {
  const profile = await newProfile("Payment save with logo",{table_mode:"disabled",cashier_shift_enabled:true});
  const logo = "https://media.test/existing-logo";
  await prepare("UPDATE pos_profiles SET config_json=json_set(config_json,'$.assets',json(?)) WHERE id=?",JSON.stringify({print_logo_url:logo}),profile.id).run();
  const token = await start(profile);
  const shift = await write(token,"/cashier-shifts",{});
  const payment_types = profile.config.payment_types.map(row=>({...row,allow_cash_float:row.id===cash,require_customer:row.id===qr}));
  const saved = await adminWrite("/profiles/"+profile.id,"PATCH",{config:{...profile.config,payment_types,assets:{print_logo_url:"stale-logo"}}},200);
  assert.ok(!Object.hasOwn(saved.config,"assets"));
  assert.ok(!Object.hasOwn(saved.pending_config,"assets"));
  assert.equal(saved.pending_config.payment_types.find(row=>row.id===qr).require_customer,true);
  await closeShift(token,shift,await reconciliation(token,shift));
  assert.ok(!Object.hasOwn((await read(token,"/context")).profile.config,"assets"));
  assert.equal((await read(token,"/context")).payment_types.find(row=>row.id===qr).require_customer,true);
});

test("offline checkout cannot omit a configured customer requirement", async () => {
  const branch="required-customer-offline";
  await prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,'Customer test')",branch,branch).run();
  const account=await adminWrite("/payment-types","POST",{name:"Offline customer account",payment_type_group:"On Account",currency:"USD"});
  const profile=await newProfile("Offline customer requirement",{table_mode:"disabled",payment_types:[
    {id:cash,currency:"USD",allow_cash_float:false},
    {id:account.id,currency:"USD",allow_cash_float:false,require_customer:true},
  ]},branch);
  const token=await start(profile);
  const {publicKey}=generateKeyPairSync("ed25519");
  await write(token,"/devices",{device_id:randomUUID(),device_name:"Customer test",public_key:Buffer.from(publicKey.export({format:"jwk"}).x,"base64url").toString("hex")});
  const {epoch}=await write(token,"/store-authority",{});
  const context=await read(token,"/context");
  const body={epoch,sequence:1,kind:"checkout",resource_id:randomUUID(),occurred_at:new Date().toISOString(),
    settings:{working_day_enabled:false,cashier_shift_enabled:false},payload:{
      currency:"USD",exchange_rate:"4000",tax_mode:"disabled",tax_rate_bps:0,table_mode:"disabled",
      customer_id:"walkin_cafe",customer_name:"Walk-in",expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null},
      lines:[{product_id:"coffee",product_name:"Coffee",price_list_id:"",quantity:1,unit_price_minor:200,base_price_override_minor:200,subtotal_minor:200,discount_minor:0,tax_minor:0,total_minor:200}],
      total_minor:200,payment_types:context.payment_types.map(({require_customer,...row})=>row),
      payments:[cashPayment(200,"USD",{payment_type_id:account.id})],receipt:{business_name:"Cafe",template:{show_tax:false},copies:1},
    }};
  const missing=await write(token,"/store-operations",body,400);
  assert.match(missing.error,/Select a customer/);
  assert.equal((await read(token,"/store-authority")).authority.last_sequence,0);
  const paid=await write(token,"/store-operations",{...body,payload:{...body.payload,customer_id:randomUUID(),customer_name:"Offline named customer"}},201);
  assert.equal(paid.status,"paid");
});

test("On Account and FOC default to requiring a customer and preserve explicit opt outs", async () => {
  const account=await adminWrite("/payment-types","POST",{name:"Default account",payment_type_group:"On Account",currency:"USD"});
  const foc=await adminWrite("/payment-types","POST",{name:"Default FOC",payment_type_group:"FOC",currency:"USD"});
  const methods=[{id:cash,currency:"USD"},{id:account.id,currency:"USD"},{id:foc.id,currency:"USD"}];
  const profile=await newProfile("Customer group defaults",{table_mode:"disabled",payment_types:methods});
  const flag=(rows,id)=>rows.find(row=>row.id===id).require_customer;
  assert.equal(flag(profile.config.payment_types,account.id),true);
  assert.equal(flag(profile.config.payment_types,foc.id),true);
  const token=await start(profile);
  assert.equal(flag((await read(token,"/context")).payment_types,cash),false);
  const optOut=methods.map(row=>({...row,require_customer:false}));
  const off=await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({table_mode:"disabled",payment_types:optOut})},200);
  assert.equal(flag(off.config.payment_types,account.id),false);
  assert.equal(flag(off.config.payment_types,foc.id),false);
  const preserved=await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({table_mode:"disabled",payment_types:methods})},200);
  assert.equal(flag(preserved.config.payment_types,account.id),false);
  assert.equal(flag(preserved.config.payment_types,foc.id),false);
  assert.equal(flag((await read(token,"/context")).payment_types,foc.id),false);
  await prepare("UPDATE pos_profiles SET config_json=json_remove(config_json,'$.payment_types[1].require_customer','$.payment_types[2].require_customer') WHERE id=?",profile.id).run();
  const legacy=(await read(token,"/context")).payment_types;
  assert.equal(flag(legacy,account.id),true);
  assert.equal(flag(legacy,foc.id),true);
  assert.equal(flag(legacy,cash),false);
  const saved=await adminWrite("/profiles/"+profile.id,"PATCH",{config:profileConfig({table_mode:"disabled",payment_types:methods})},200);
  assert.equal(flag(saved.config.payment_types,account.id),true);
  assert.equal(flag(saved.config.payment_types,foc.id),true);
});

test("payment setting guards follow affected profiles and their offline branch", async (t) => {
  const branch="payment-settings-authority";
  const separate="payment-settings-separate";
  await db.batch([branch,separate].map(id=>prepare(
    "INSERT INTO branches(id,business_id,slug,name) VALUES (?,'cafe',?,?)",id,id,id)));
  const method=label=>adminWrite("/payment-types","POST",{
    name:"Authority guard "+label,payment_type_group:"QR Payment",currency:"USD",
  });
  const [hostPayment,peerPayment,pendingPayment,separatePayment,unusedPayment]=await Promise.all(
    ["host","peer","pending","other branch","unused"].map(method));
  const settings=payment=>({table_mode:"disabled",payment_types:[{id:payment.id,currency:"USD"}],default_payment_type_id:payment.id});
  const host=await newProfile("Payment authority host",settings(hostPayment),branch);
  const peer=await newProfile("Payment authority peer",settings(peerPayment),branch);
  const outside=await newProfile("Payment authority other branch",settings(separatePayment),separate);
  await prepare("UPDATE pos_profiles SET pending_config_json=? WHERE id=?",
    JSON.stringify({...peer.config,...settings(pendingPayment)}),peer.id).run();
  const token=await start(host);
  const key=generateKeyPairSync("ed25519").publicKey.export({format:"jwk"}).x;
  await write(token,"/devices",{device_id:randomUUID(),device_name:"Payment guard host",
    public_key:Buffer.from(key,"base64url").toString("hex")});
  const {epoch}=await write(token,"/store-authority",{});
  t.after(()=>write(token,"/store-authority",{epoch,last_sequence:0},200,randomUUID(),"DELETE"));
  const patch=(payment,expected)=>adminWrite("/payment-types/"+payment.id,"PATCH",{payment_type_group:"Bank"},expected);
  assert.equal((await patch(unusedPayment,200)).payment_type_group,"Bank");
  assert.equal((await patch(separatePayment,200)).payment_type_group,"Bank");
  const refreshed=await adminWrite("/profiles/"+outside.id,"GET",undefined,200);
  assert.ok(refreshed.version>outside.version);
  for(const payment of [hostPayment,peerPayment,pendingPayment]) {
    const denied=await patch(payment,409);
    assert.match(denied.error,/Release the offline POS register/);
    assert.equal((await adminWrite("/payment-types/"+payment.id,"GET",undefined,200)).payment_type_group,"QR Payment");
  }
  assert.equal((await read(token,"/store-authority")).authority.epoch,epoch);
});

test("a QR-labelled payment in the Cash group blocks duplicate USD cash methods until corrected", async () => {
  const qrLabelled=await adminWrite("/payment-types","POST",{name:"Save regression ACLEDA QR USD",payment_type_group:"Cash",currency:"USD"});
  const methods=[{id:cash,currency:"USD",allow_cash_float:true},{id:cashKHR,currency:"KHR",allow_cash_float:true},{id:qrLabelled.id,currency:"USD",allow_cash_float:true}];
  const rejected=await adminWrite("/profiles","POST",{name:"Invalid duplicate drawer",branch_id:main,config:profileConfig({payment_types:methods})},400);
  assert.match(rejected.error,/at most one cash payment type per currency/);
  await adminWrite("/payment-types/"+qrLabelled.id,"PATCH",{payment_type_group:"QR Payment"},200);
  const profile=await newProfile("Corrected QR save",{payment_types:methods});
  assert.equal(profile.config.payment_types.length,3);
  const token=await start(profile);
  assert.equal((await read(token,"/context")).payment_types.find(row=>row.id===qrLabelled.id).kind,"qr");
});


test("printer directory CRUD persists every grouping and scopes records to the business", async () => {
  const created = await adminWrite("/printers", "POST", { printer_name: "  Kitchen printer  " });
  assert.equal(created.business_id, "cafe");
  assert.equal(created.printer_type, "Receipt Printer");
  assert.equal(created.printer_name, "Kitchen printer");
  assert.equal(created.group_item_by, "Order");
  assert.match(created.id, /^printer_[a-f0-9]{32}$/);
  assert.deepEqual(await adminWrite("/printers/" + created.id, "GET", undefined, 200), created);
  for (const group_item_by of ["Line Item", "Quantity", "Order"]) {
    const updated = await adminWrite("/printers/" + created.id, "PATCH", { group_item_by }, 200);
    assert.equal(updated.group_item_by, group_item_by);
    assert.equal(updated.printer_name, "Kitchen printer");
  }
  const renamed = await adminWrite("/printers/" + created.id, "PATCH", { printer_name: "Kitchen tickets" }, 200);
  assert.equal(renamed.printer_name, "Kitchen tickets");
  assert.equal(renamed.group_item_by, "Order");
  const otherToken = (await status(await request("/api/auth/login", null, "POST", {
    email: emailFor("stranger"), passwordProof: proofFor(emailFor("stranger")), authVersion: version,
  }), 200)).token;
  const other = await adminWrite("/printers", "POST", { printer_name: "Other business", group_item_by: "Quantity" }, 201, otherToken);
  assert.equal(other.business_id, "other");
  assert.ok(!(await adminWrite("/printers", "GET", undefined, 200)).printers.some(row => row.id === other.id));
  assert.ok(!(await adminWrite("/printers", "GET", undefined, 200, otherToken)).printers.some(row => row.id === created.id));
  for (const method of ["GET", "PATCH", "DELETE"])
    await adminWrite("/printers/" + other.id, method, method === "PATCH" ? { printer_name: "Hijacked" } : undefined, 404);
  await adminWrite("/printers", "POST", { printer_name: "Wrong tenant", business_id: "other" }, 400);
  await adminWrite("/printers/" + created.id, "PATCH", { business_id: "other" }, 400);
  assert.equal((await adminWrite("/printers/" + created.id, "GET", undefined, 200)).business_id, "cafe");
  await adminWrite("/printers/" + other.id, "DELETE", undefined, 200, otherToken);
  await adminWrite("/printers/" + created.id, "DELETE", undefined, 200);
  await adminWrite("/printers/" + created.id, "GET", undefined, 404);
});

test("printer validation and pagination reject invalid fields without losing saved settings", async () => {
  for (const body of [
    {}, { printer_name: " " }, { printer_name: "x".repeat(121) }, { printer_name: 123 },
    { printer_name: "Kitchen", group_item_by: "Other" }, { printer_name: "Kitchen", group_item_by: null },
  ]) await adminWrite("/printers", "POST", body, 400);
  const a = await adminWrite("/printers", "POST", { printer_name: "A printer", group_item_by: "Line Item" });
  const b = await adminWrite("/printers", "POST", { printer_name: "B printer", group_item_by: "Quantity" });
  const first = await adminWrite("/printers?page_size=1", "GET", undefined, 200);
  const second = await adminWrite("/printers?page=2&page_size=1", "GET", undefined, 200);
  assert.deepEqual(first.printers.map(row => row.id), [a.id]);
  assert.equal(first.page_size, 1);
  assert.equal(first.has_more, true);
  assert.deepEqual(second.printers.map(row => row.id), [b.id]);
  assert.equal(second.has_more, false);
  await adminWrite("/printers/" + a.id, "PATCH", { printer_name: " ", group_item_by: "Order" }, 400);
  assert.equal((await adminWrite("/printers/" + a.id, "GET", undefined, 200)).group_item_by, "Line Item");
  await adminWrite("/printers/" + a.id, "PUT", { printer_name: "No" }, 405);
  await adminWrite("/printers", "DELETE", undefined, 405);
  await adminWrite("/printers/missing", "PATCH", { printer_name: "Missing" }, 404);
  await adminWrite("/printers/" + a.id, "DELETE", undefined, 200);
  await adminWrite("/printers/" + b.id, "DELETE", undefined, 200);
});

test("printer settings require an Admin Control manager and respect disabled page access", async () => {
  await status(await request(setup + "/printers", null), 401);
  await adminWrite("/printers", "GET", undefined, 401, discovery);
  const user = "printer-editor";
  await account(user, "cafe", "editor");
  const editor = (await status(await request("/api/auth/login", null, "POST", {
    email: emailFor(user), passwordProof: proofFor(emailFor(user)), authVersion: version,
  }), 200)).token;
  await adminWrite("/printers", "GET", undefined, 403, editor);
  await adminWrite("/printers", "POST", { printer_name: "Not allowed" }, 403, editor);
  const access = await status(await request("/api/admin/workspace-access", admin), 200);
  assert.ok(access.accessibleControlPages.includes("printers"));
  const disabled = await prepare("SELECT disabled_control_pages_json FROM businesses WHERE id='cafe'").first("disabled_control_pages_json");
  try {
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'", JSON.stringify([...JSON.parse(disabled), "printers"])).run();
    await adminWrite("/printers", "GET", undefined, 403);
    await adminWrite("/printers", "POST", { printer_name: "Disabled" }, 403);
    assert.ok(!(await status(await request("/api/admin/workspace-access", admin), 200)).accessibleControlPages.includes("printers"));
  } finally {
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'", disabled).run();
  }
});

test("open products retain entered names and prices while normal products keep catalog names", async () => {
  const profile = await newProfile('Open product orders', {table_mode: 'disabled', working_day_enabled: false, cashier_shift_enabled: false});
  const token = await start(profile);
  const original = await prepare('SELECT is_open_product FROM products WHERE id=?', 'coffee').first('is_open_product');
  try {
    await prepare('UPDATE products SET is_open_product=0 WHERE id=?', 'coffee').run();
    const regular = await write(token, '/sales', {lines: [coffee(1, {product_name: 'Spoofed name'})]});
    assert.notEqual(regular.lines[0].product_name, 'Spoofed name');
    await prepare('UPDATE products SET is_open_product=1 WHERE id=?', 'coffee').run();
    await write(token, '/sales', {lines: [coffee(1, {base_price_override_minor: 725})]}, 400);
    await write(token, '/sales', {lines: [coffee(1, {product_name: 'Requested dish'})]}, 400);
    const bill = await write(token, '/sales', {lines: [coffee(1, {product_name: 'Requested dish', base_price_override_minor: 725})]});
    assert.equal(bill.lines[0].product_name, 'Requested dish');
    assert.equal(bill.lines[0].unit_price_minor, 725);
    const paid = await write(token, '/sales/' + bill.id + '/checkout', {
      revision: bill.revision, expected_total_minor: bill.total_minor,
      payments: [cashPayment(bill.total_minor)],
    }, 200);
    assert.equal(paid.lines[0].product_name, 'Requested dish');
    assert.equal((await read(token, '/sales/' + bill.id)).lines[0].product_name, 'Requested dish');
  } finally {
    await prepare('UPDATE products SET is_open_product=? WHERE id=?', original, 'coffee').run();
  }
});


test("printer types allow None for receipts and require grouping for KOT on create and edit", async () => {
  const receipt = await adminWrite("/printers", "POST", {
    printer_name: "Receipt only", printer_type: "Receipt Printer", group_item_by: "None",
  });
  assert.equal(receipt.printer_type, "Receipt Printer");
  assert.equal(receipt.group_item_by, "None");
  assert.deepEqual((await adminWrite("/printers", "GET", undefined, 200)).printers.find(row => row.id === receipt.id), receipt);
  assert.equal((await adminWrite("/printers/" + receipt.id, "PATCH", { printer_name: "Till receipt" }, 200)).group_item_by, "None");
  await adminWrite("/printers/" + receipt.id, "PATCH", { printer_type: "KOT Printer" }, 400);
  assert.equal((await adminWrite("/printers/" + receipt.id, "GET", undefined, 200)).printer_type, "Receipt Printer");
  const kot = await adminWrite("/printers/" + receipt.id, "PATCH", { printer_type: "KOT Printer", group_item_by: "Line Item" }, 200);
  assert.equal(kot.printer_type, "KOT Printer");
  assert.equal(kot.group_item_by, "Line Item");
  for (const group_item_by of ["None", "", null]) {
    await adminWrite("/printers/" + kot.id, "PATCH", { group_item_by }, 400);
    await adminWrite("/printers", "POST", { printer_name: "Invalid KOT", printer_type: "KOT Printer", group_item_by }, 400);
  }
  assert.equal((await adminWrite("/printers/" + kot.id, "GET", undefined, 200)).group_item_by, "Line Item");
  for (const group_item_by of ["Order", "Line Item", "Quantity"]) {
    const row = await adminWrite("/printers", "POST", { printer_name: "Kitchen " + group_item_by, printer_type: "KOT Printer", group_item_by });
    assert.equal(row.printer_type, "KOT Printer");
    assert.equal(row.group_item_by, group_item_by);
    await adminWrite("/printers/" + row.id, "DELETE", undefined, 200);
  }
  for (const printer_type of ["Other", "", null]) {
    await adminWrite("/printers", "POST", { printer_name: "Invalid type", printer_type }, 400);
    await adminWrite("/printers/" + kot.id, "PATCH", { printer_type }, 400);
  }
  const back = await adminWrite("/printers/" + kot.id, "PATCH", { printer_type: "Receipt Printer", group_item_by: "None" }, 200);
  assert.equal(back.group_item_by, "None");
  await assert.rejects(prepare("UPDATE printers SET printer_type='KOT Printer' WHERE id=?", kot.id).run(), /CHECK constraint failed/);
  await adminWrite("/printers/" + kot.id, "DELETE", undefined, 200);
});


test("product kitchen printers round-trip atomically through editor and both catalog modes", async () => {
  const a = await adminWrite("/printers", "POST", { printer_name: "Kitchen A", printer_type: "KOT Printer", group_item_by: "Order" });
  const b = await adminWrite("/printers", "POST", { printer_name: "Kitchen B", printer_type: "KOT Printer", group_item_by: "Quantity" });
  const receipt = await adminWrite("/printers", "POST", { printer_name: "Receipt only", printer_type: "Receipt Printer", group_item_by: "None" });
  const foreign = (await status(await request("/api/auth/login",null,"POST",{
    email:emailFor("stranger"),passwordProof:proofFor(emailFor("stranger")),authVersion:version,
  }),200)).token;
  const other = await adminWrite("/printers","POST",{printer_name:"Other kitchen",printer_type:"KOT Printer"},201,foreign);
  const profile = await newProfile("Kitchen product metadata",{catalog_mode:"category",selected_ids:["drinks"]});
  const token = await start(profile);
  await prepare(`INSERT INTO price_lists(id,business_id,name,is_normal)
    SELECT 'kitchen-options-normal','cafe','Normal Rate',1
    WHERE NOT EXISTS (SELECT 1 FROM price_lists WHERE business_id='cafe' AND is_normal=1)`).run();
  const body = { revenueGroup:"general", nameKm:"Kitchen option product",categoryId:"coffee-category",priceCents:3 };
  const saved=[];
  const save = async(id,changes,expected=id?200:201) => status(await request(
    "/api/admin/products"+(id?"/"+id:""),admin,id?"PUT":"POST",{...body,...changes}),expected);
  const detail = async id => (await status(await request("/api/admin/catalog?productId="+id,admin),200)).products[0];
  const catalog = async id => (await read(token,"/catalog")).products.find(row=>row.id===id);
  try {
    const plain=await save(null,{});saved.push(plain.id);
    assert.equal((await detail(plain.id)).allowSendToKitchen,0);
    assert.deepEqual((await detail(plain.id)).printerIds,[]);
    assert.equal((await catalog(plain.id)).allow_send_to_kitchen,false);
    assert.deepEqual((await catalog(plain.id)).printers,[]);
    const created=await save(null,{allowSendToKitchen:true,printerIds:[a.id,a.id,b.id]});saved.push(created.id);
    assert.equal((await detail(created.id)).allowSendToKitchen,1);
    assert.deepEqual((await detail(created.id)).printerIds.toSorted(),[a.id,b.id].toSorted());
    assert.equal((await prepare("SELECT COUNT(*) AS count FROM product_printers WHERE product_id=?",created.id).first()).count,2);
    const expectedPrinters=[a,b].map(({id,printer_name,group_item_by})=>({id,printer_name,group_item_by}));
    assert.equal((await catalog(created.id)).allow_send_to_kitchen,true);
    assert.deepEqual((await catalog(created.id)).printers,expectedPrinters);
    await prepare("INSERT INTO menu_products(business_id,menu_id,product_id) VALUES ('cafe','coffee-menu',?)",created.id).run();
    const menuToken=await start(await newProfile("Kitchen menu metadata",{catalog_mode:"menu",selected_ids:["main-menu"]}));
    for(const path of ["/catalog","/catalog?menu_id=coffee-menu"])
      assert.deepEqual((await read(menuToken,path)).products.find(row=>row.id===created.id).printers,expectedPrinters);
    await save(created.id,{nameKm:"Renamed without routing fields"});
    assert.deepEqual((await catalog(created.id)).printers,expectedPrinters);
    for(const printerIds of [[receipt.id],[other.id],["missing-printer"],[],null,"bad",[123],["bad/id"]]) {
      await save(created.id,{allowSendToKitchen:true,printerIds},400);
      await save(null,{allowSendToKitchen:true,printerIds},400);
    }
    for(const allowSendToKitchen of ["false",null,2]) await save(created.id,{allowSendToKitchen},400);
    await save(null,{allowSendToKitchen:true},400);
    await save(null,{allowSendToKitchen:false,printerIds:[a.id]},400);
    assert.deepEqual((await catalog(created.id)).printers,expectedPrinters);
    await status(await request("/api/admin/products/"+created.id,foreign,"PUT",{...body,allowSendToKitchen:true,printerIds:[other.id]}),404);
    await adminWrite("/printers/"+a.id,"DELETE",undefined,409);
    await adminWrite("/printers/"+a.id,"PATCH",{printer_type:"Receipt Printer",group_item_by:"None"},409);
    assert.equal((await adminWrite("/printers/"+a.id,"GET",undefined,200)).printer_type,"KOT Printer");
    await assert.rejects(prepare("UPDATE printers SET printer_type='Receipt Printer' WHERE id=?",a.id).run(),/PRODUCT_PRINTER_REQUIRES_KOT/);
    await assert.rejects(prepare("INSERT INTO product_printers(business_id,product_id,printer_id) VALUES ('cafe',?,?)",created.id,receipt.id).run(),/PRODUCT_PRINTER_REQUIRES_KOT/);
    await assert.rejects(prepare("INSERT INTO product_printers(business_id,product_id,printer_id) VALUES ('other',?,?)",created.id,other.id).run(),/FOREIGN KEY/);
    await save(created.id,{printerIds:[b.id]});
    assert.deepEqual((await catalog(created.id)).printers,[expectedPrinters[1]]);
    await adminWrite("/printers/"+a.id,"PATCH",{printer_type:"Receipt Printer",group_item_by:"None"},200);
    await save(created.id,{allowSendToKitchen:0});
    assert.equal((await detail(created.id)).allowSendToKitchen,0);
    assert.deepEqual((await detail(created.id)).printerIds,[]);
    assert.deepEqual((await catalog(created.id)).printers,[]);
    await save(created.id,{allowSendToKitchen:1},400);
    await save(created.id,{allowSendToKitchen:1,printerIds:[b.id]});
    await status(await request("/api/admin/products/"+created.id,admin,"DELETE"),200);
    assert.equal((await prepare("SELECT COUNT(*) AS count FROM product_printers WHERE product_id=?",created.id).first()).count,0);
    await adminWrite("/printers/"+b.id,"DELETE",undefined,200);
  } finally {
    await prepare("DELETE FROM products WHERE id IN (SELECT value FROM json_each(?))",JSON.stringify(saved)).run();
    await prepare("DELETE FROM printers WHERE id IN (SELECT value FROM json_each(?))",JSON.stringify([a.id,b.id,receipt.id,other.id])).run();
    await prepare("DELETE FROM price_lists WHERE id='kitchen-options-normal'").run();
  }
});

test("product kitchen printer lookup is catalog-scoped and shows only this business's KOT printers", async () => {
  const kot=await adminWrite("/printers","POST",{printer_name:"Lookup kitchen",printer_type:"KOT Printer"});
  const receipt=await adminWrite("/printers","POST",{printer_name:"Lookup receipt"});
  const endpoint="/api/admin/products/printer-options";
  const disabled=await prepare("SELECT disabled_control_pages_json FROM businesses WHERE id='cafe'").first("disabled_control_pages_json");
  try {
    await status(await request(endpoint,null),401);
    await account("kitchen-catalog-editor","cafe","editor");
    const editor=(await status(await request("/api/auth/login",null,"POST",{
      email:emailFor("kitchen-catalog-editor"),passwordProof:proofFor(emailFor("kitchen-catalog-editor")),authVersion:version,
    }),200)).token;
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",JSON.stringify(["printers"])).run();
    const choices=await status(await request(endpoint,editor),200);
    assert.ok(choices.printers.some(row=>row.id===kot.id));
    assert.ok(!choices.printers.some(row=>row.id===receipt.id));
    assert.deepEqual(choices.printers.find(row=>row.id===kot.id),{id:kot.id,printer_name:kot.printer_name,printer_type:kot.printer_type,group_item_by:kot.group_item_by});
    const stranger=(await status(await request("/api/auth/login",null,"POST",{
      email:emailFor("stranger"),passwordProof:proofFor(emailFor("stranger")),authVersion:version,
    }),200)).token;
    assert.ok(!(await status(await request(endpoint,stranger),200)).printers.some(row=>row.id===kot.id));
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",JSON.stringify(["catalog"])).run();
    await status(await request(endpoint,editor),403);
  } finally {
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",disabled).run();
    await prepare("DELETE FROM printers WHERE id IN (?,?)",kot.id,receipt.id).run();
  }
});

test("signed-in profile switching rechecks grants and retains password authorization boundaries", async () => {
  await account("profile-switch-staff", "cafe", "editor");
  const first = await newProfile("Switch source", {});
  const second = await newProfile("Switch target", {});
  const foreign = await newProfile("Switch other branch", {}, "other-branch");
  for (const profile of [first, second, foreign]) {
    await prepare("INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES ('cafe',?,?)",
      profile.id, "profile-switch-staff").run();
  }
  const token = await start(first, await login("profile-switch-staff"));
  const listed = (await read(token, "/profiles")).profiles.map(p => p.id);
  assert.deepEqual(new Set(listed), new Set([first.id, second.id, foreign.id]));
  const sourceHash = createHash("sha256").update(token).digest("hex");
  await prepare("UPDATE pos_sessions SET expires_at=unixepoch()+600 WHERE token_hash=?", sourceHash).run();
  const switched = await start(second, token);
  const sourceExpiry = (await prepare("SELECT expires_at FROM pos_sessions WHERE token_hash=?", sourceHash).first()).expires_at;
  const targetExpiry = (await prepare("SELECT expires_at FROM pos_sessions WHERE token_hash=?", createHash("sha256").update(switched).digest("hex")).first()).expires_at;
  assert.ok(targetExpiry <= sourceExpiry);
  assert.equal((await read(switched, "/context")).profile.id, second.id);
  assert.equal((await read(token, "/context")).profile.id, first.id);
  await write(token, "/sessions", {profile_id: foreign.id}, 404);
  await prepare("DELETE FROM pos_profile_grants WHERE profile_id=? AND user_id=?",
    second.id, "profile-switch-staff").run();
  assert.ok(!(await read(token, "/profiles")).profiles.some(p => p.id === second.id));
  await write(token, "/sessions", {profile_id: second.id}, 404);
  await prepare("UPDATE pos_sessions SET issued_by_device=1 WHERE token_hash=?",
    createHash("sha256").update(token).digest("hex")).run();
  assert.equal((await write(token, "/sessions", {profile_id: first.id}, 403)).code, "PASSWORD_SESSION_REQUIRED");
  await prepare("DELETE FROM pos_profile_grants WHERE profile_id=? AND user_id=?",
    first.id, "profile-switch-staff").run();
  assert.equal((await read(token, "/profiles", 403)).code, "PROFILE_ACCESS_REVOKED");
});


test("POS profile user choices are business-scoped and require manager access", async () => {
  const path=setup+"/profile-users";
  await status(await request(path,null),401);
  await status(await request(path,discovery),401);
  const choices=await status(await request(path,admin),200);
  assert.ok(choices.users.some(user=>user.id==='owner'&&user.role==='owner'));
  assert.ok(choices.users.some(user=>user.id==='username-manager'&&user.role==='manager'));
  assert.ok(choices.users.some(user=>user.id==='cashier'&&user.role==='editor'));
  assert.ok(!choices.users.some(user=>user.id==='stranger'));
  for(const user of choices.users) assert.deepEqual(Object.keys(user).toSorted(),['id','name','email','role'].toSorted());
  const adminLogin=async user=>(await status(await request('/api/auth/login',null,'POST',{
    email:emailFor(user),passwordProof:proofFor(emailFor(user)),authVersion:version,
  }),200)).token;
  await status(await request(path,await adminLogin('cashier')),403);
  await status(await request(path,await adminLogin('username-manager')),200);
  const other=await status(await request(path,await adminLogin('stranger')),200);
  assert.deepEqual(other.users.map(user=>user.id),['stranger']);
  const disabled=await prepare("SELECT disabled_control_pages_json FROM businesses WHERE id='cafe'").first('disabled_control_pages_json');
  try {
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",JSON.stringify(['users'])).run();
    await status(await request(path,admin),200);
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",JSON.stringify(['posProfiles'])).run();
    await status(await request(path,admin),403);
  } finally {
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",disabled).run();
  }
});

test("POS profile user selection and Users page share the same live grants", async () => {
  const a='profile-selected-staff-a',b='profile-selected-staff-b';
  await account(a,'cafe','editor');await account(b,'cafe','editor');
  const profile=await newProfile('Users selected from profile');
  const grantsPath='/profiles/'+profile.id+'/grants';
  assert.deepEqual((await adminWrite(grantsPath,'GET',undefined,200)).user_ids,[]);
  assert.deepEqual((await adminWrite(grantsPath,'PUT',{user_ids:[a]},200)).user_ids,[a]);
  const users=async()=>(await status(await request('/api/admin/users',admin),200)).users;
  let staff=(await users()).find(user=>user.id===a);
  assert.deepEqual(staff.profile_ids,[profile.id]);
  assert.deepEqual((await users()).find(user=>user.id===b).profile_ids,[]);
  const staffSession=await start(profile,await login(a));
  await read(staffSession,'/context');
  // Invalid or foreign selections must not revoke the existing valid grant.
  for(const user_ids of [['stranger'],[a,a],['missing-user'],null,'bad'])
    await adminWrite(grantsPath,'PUT',{user_ids},400);
  assert.deepEqual((await adminWrite(grantsPath,'GET',undefined,200)).user_ids,[a]);
  // The user editor writes to the same table, so the profile editor immediately sees it.
  await status(await request('/api/admin/users/'+a,admin,'PATCH',{
    name:staff.name,role:'editor',username:staff.username??'',profile_ids:[],permissions:staff.permissions,
  }),200);
  assert.deepEqual((await adminWrite(grantsPath,'GET',undefined,200)).user_ids,[]);
  assert.equal((await read(staffSession,'/context',403)).code,'PROFILE_ACCESS_REVOKED');
  await adminWrite(grantsPath,'PUT',{user_ids:[a,b]},200);
  staff=(await users()).find(user=>user.id===a);
  assert.deepEqual(staff.profile_ids,[profile.id]);
  assert.deepEqual((await users()).find(user=>user.id===b).profile_ids,[profile.id]);
  assert.equal((await adminWrite('/profiles/'+profile.id,'GET',undefined,200)).id,profile.id);
  assert.equal((await prepare('SELECT COUNT(*) AS count FROM pos_profiles WHERE id=?',profile.id).first()).count,1);
  assert.deepEqual((await adminWrite(grantsPath,'GET',undefined,200)).user_ids,[a,b]);
  await adminWrite(grantsPath,'PUT',{user_ids:[]},200);
});

test("pending profile payment methods apply to existing bills without changing totals", async () => {
  const originalConfig = {working_day_enabled: false, cashier_shift_enabled: false,
    payment_types: [{id: cash, currency: "USD"}, {id: cashKHR, currency: "KHR"}],
    default_payment_type_id: cash};
  const profile = await newProfile("Updated payment options", originalConfig);
  const token = await start(profile);
  const bill = await write(token, "/sales", {lines: [coffee()]});
  const enabled = [{id: qr, currency: "USD", require_customer: false},
    {id: cash, currency: "USD"}, {id: cashKHR, currency: "KHR"}];
  const changed = await adminWrite(`/profiles/${profile.id}`, "PATCH", {
    config: profileConfig({...originalConfig, payment_types: enabled, default_payment_type_id: qr}),
  }, 200);
  assert.ok(changed.pending_config);
  const active = JSON.parse((await prepare("SELECT config_json FROM pos_profiles WHERE id=?",profile.id).first()).config_json);
  assert.deepEqual(active.payment_types.map(t => t.id), [cash, cashKHR]);
  const context = await read(token, "/context");
  assert.deepEqual(context.payment_types.map(t => t.id), [qr, cash, cashKHR]);
  assert.equal(context.profile.config.default_payment_type_id, qr);
  assert.equal(context.payment_types[0].require_customer, false);
  const paid = await write(token, `/sales/${bill.id}/checkout`, {
    revision: bill.revision, expected_total_minor: bill.total_minor,
    payments: [{payment_type_id: qr, currency: "USD", amount_minor: bill.total_minor, reference: "regression-test"}],
  }, 200);
  assert.equal(paid.total_minor, bill.total_minor);
  assert.equal(paid.payments[0].payment_type_id, qr);
});


test("POS printer directory is authenticated, business scoped and included in cached context", async () => {
  const profile = await newProfile("Receipt routing", {table_mode:"disabled"});
  const token = await start(profile);
  const receipt = await adminWrite("/printers", "POST", {printer_name:"Cashier receipt",printer_type:"Receipt Printer"});
  const kot = await adminWrite("/printers", "POST", {printer_name:"Kitchen receipt test",printer_type:"KOT Printer"});
  await prepare("INSERT INTO printers(id,business_id,printer_name,printer_type,group_item_by) VALUES ('foreign-receipt','other','Foreign receipt','Receipt Printer','None')").run();
  try {
    await status(await request(prefix+"/printers", null), 401);
    await status(await request(prefix+"/printers", discovery), 403);
    const list = await read(token, "/printers");
    assert.equal(list.has_more, false);
    assert.ok(list.printers.some(row => row.id === receipt.id && row.printer_type === "Receipt Printer"));
    assert.ok(list.printers.some(row => row.id === kot.id && row.printer_type === "KOT Printer"));
    assert.ok(!list.printers.some(row => row.id === "foreign-receipt"));
    assert.deepEqual((await read(token,"/context")).printers, list.printers);
    await write(token,"/printers",{},405);
  } finally {
    await prepare("DELETE FROM printers WHERE id IN (?,?,?)",receipt.id,kot.id,"foreign-receipt").run();
  }
});


test("printer product assignment expands categories and upserts overlapping selections without duplicates", async () => {
  const printer=await adminWrite('/printers','POST',{printer_name:'Bulk kitchen',printer_type:'KOT Printer'});
  const otherPrinter=await adminWrite('/printers','POST',{printer_name:'Existing kitchen',printer_type:'KOT Printer'});
  const categoryIds=['assign-food','assign-starters','assign-drinks','assign-empty'];
  const productIds=['assign-main','assign-starter','assign-drink','assign-extra'];
  const endpoint=setup+'/printers/'+printer.id+'/products';
  const get=async suffix=>status(await request(endpoint+(suffix??''),admin),200);
  const post=async body=>status(await request(endpoint,admin,'POST',body),200);
  await prepare(`INSERT INTO categories(id,business_id,parent_id,name,slug) VALUES
    ('assign-food','cafe',NULL,'Assignment food','assign-food'),
    ('assign-starters','cafe','assign-food','Assignment starters','assign-starters'),
    ('assign-drinks','cafe',NULL,'Assignment drinks','assign-drinks'),
    ('assign-empty','cafe',NULL,'Assignment empty','assign-empty')`).run();
  await prepare(`INSERT INTO products(id,business_id,category_id,name,code,slug,price_cents) VALUES
    ('assign-main','cafe','assign-food','Assignment main','MAIN','assign-main',5),
    ('assign-starter','cafe','assign-starters','Assignment starter','START','assign-starter',2),
    ('assign-drink','cafe','assign-drinks','Assignment drink','DRINK','assign-drink',1),
    ('assign-extra','cafe','assign-drinks','Assignment extra','EXTRA','assign-extra',3)`).run();
  try {
    await prepare("INSERT INTO product_printers(business_id,product_id,printer_id) VALUES ('cafe','assign-main',?)",otherPrinter.id).run();
    const first=await get('?category_id=assign-food&page_size=1');
    assert.equal(first.total,2);assert.equal(first.has_more,true);
    assert.deepEqual(first.products.map(row=>row.id),['assign-main']);
    assert.equal(first.products[0].assigned,false);
    assert.equal(first.categories.find(row=>row.id==='assign-food').product_count,1);
    assert.equal(first.categories.find(row=>row.id==='assign-starters').parent_id,'assign-food');
    assert.ok(!first.categories.some(row=>row.id==='other-cat'));
    const second=await get('?category_id=assign-food&page=2&page_size=1');
    assert.deepEqual(second.products.map(row=>row.id),['assign-starter']);assert.equal(second.has_more,false);
    assert.deepEqual((await get('?category_id=assign-food&query=START')).products.map(row=>row.id),['assign-starter']);
    assert.equal((await get('?category_id=assign-food&query=%25')).total,0);
    const selection={category_ids:['assign-food','assign-starters','assign-food'],product_ids:['assign-starter','assign-drink','assign-drink']};
    assert.deepEqual(await post(selection),{matched:3,added:3,already_assigned:0});
    assert.deepEqual(await post(selection),{matched:3,added:0,already_assigned:3});
    assert.deepEqual(await post({product_ids:['assign-main']}),{matched:1,added:0,already_assigned:1});
    const links=await prepare('SELECT product_id FROM product_printers WHERE business_id=? AND printer_id=? ORDER BY product_id','cafe',printer.id).all();
    assert.deepEqual(links.results.map(row=>row.product_id),['assign-drink','assign-main','assign-starter']);
    assert.ok(await prepare("SELECT 1 FROM product_printers WHERE product_id='assign-main' AND printer_id=?",otherPrinter.id).first());
    const flags=await prepare("SELECT id,allow_send_to_kitchen FROM products WHERE id IN (SELECT value FROM json_each(?)) ORDER BY id",JSON.stringify(productIds)).all();
    assert.deepEqual(Object.fromEntries(flags.results.map(row=>[row.id,row.allow_send_to_kitchen])),{
      'assign-drink':1,'assign-extra':0,'assign-main':1,'assign-starter':1,
    });
    assert.ok((await get('?query=Assignment')).products.filter(row=>row.id!=='assign-extra').every(row=>row.assigned));
    const product=(await status(await request('/api/admin/catalog?productId=assign-main',admin),200)).products[0];
    assert.equal(product.allowSendToKitchen,1);assert.deepEqual(product.printerIds.toSorted(),[printer.id,otherPrinter.id].toSorted());
    assert.deepEqual(await post({category_ids:['assign-empty']}),{matched:0,added:0,already_assigned:0});
    const concurrent=await Promise.all([post({product_ids:['assign-extra']}),post({product_ids:['assign-extra']})]);
    assert.equal(concurrent.reduce((count,result)=>count+result.added,0),1);
    assert.equal((await prepare("SELECT COUNT(*) AS count FROM product_printers WHERE business_id='cafe' AND product_id='assign-extra' AND printer_id=?",printer.id).first()).count,1);
  } finally {
    await prepare('DELETE FROM products WHERE id IN (SELECT value FROM json_each(?))',JSON.stringify(productIds)).run();
    await prepare('DELETE FROM categories WHERE id IN (SELECT value FROM json_each(?))',JSON.stringify(categoryIds)).run();
    await prepare('DELETE FROM printers WHERE id IN (?,?)',printer.id,otherPrinter.id).run();
  }
});

test("printer product assignment rejects foreign, invalid and unauthorized requests without side effects", async () => {
  const kot=await adminWrite('/printers','POST',{printer_name:'Secure assignment',printer_type:'KOT Printer'});
  const receipt=await adminWrite('/printers','POST',{printer_name:'No product assignment',printer_type:'Receipt Printer'});
  await prepare("INSERT INTO printers(id,business_id,printer_name,printer_type,group_item_by) VALUES ('assign-foreign-printer','other','Other kitchen','KOT Printer','Order')").run();
  const endpoint=setup+'/printers/'+kot.id+'/products';
  const original=(await prepare("SELECT allow_send_to_kitchen FROM products WHERE id='coffee'").first()).allow_send_to_kitchen;
  const disabled=await prepare("SELECT disabled_control_pages_json FROM businesses WHERE id='cafe'").first('disabled_control_pages_json');
  try {
    await status(await request(endpoint,null),401);
    await status(await request(endpoint,discovery),401);
    await account('printer-assignment-editor','cafe','editor');
    const editor=(await status(await request('/api/auth/login',null,'POST',{
      email:emailFor('printer-assignment-editor'),passwordProof:proofFor(emailFor('printer-assignment-editor')),authVersion:version,
    }),200)).token;
    await status(await request(endpoint,editor),403);
    await status(await request(endpoint,editor,'POST',{product_ids:['coffee']}),403);
    for(const method of ['GET','POST']) {
      await status(await request(setup+'/printers/assign-foreign-printer/products',admin,method,method==='POST'?{product_ids:['coffee']}:undefined),404);
      await status(await request(setup+'/printers/'+receipt.id+'/products',admin,method,method==='POST'?{product_ids:['coffee']}:undefined),400);
    }
    for(const body of [{},{product_ids:[]},{category_ids:null},{product_ids:'coffee'},{product_ids:[123]},
      {product_ids:['coffee','other-product']},{category_ids:['other-cat']},{product_ids:['missing']},
      {category_ids:['missing']},{product_ids:['coffee'],category_ids:['other-cat']},
      {product_ids:['coffee'],business_id:'other'},{product_ids:['bad/id']}]) {
      await status(await request(endpoint,admin,'POST',body),400);
    }
    await status(await request(endpoint+'?category_id=other-cat',admin),404);
    await status(await request(endpoint+'?page=0',admin),400);
    await status(await request(endpoint+'?query='+ 'x'.repeat(121),admin),400);
    await status(await request(endpoint,admin,'DELETE'),405);
    assert.equal((await prepare('SELECT COUNT(*) AS count FROM product_printers WHERE printer_id=?',kot.id).first()).count,0);
    assert.equal((await prepare("SELECT allow_send_to_kitchen FROM products WHERE id='coffee'").first()).allow_send_to_kitchen,original);
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",JSON.stringify(['printers'])).run();
    await status(await request(endpoint,admin),403);
    await status(await request(endpoint,admin,'POST',{product_ids:['coffee']}),403);
  } finally {
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id='cafe'",disabled).run();
    await prepare('DELETE FROM printers WHERE id IN (?,?,?)',kot.id,receipt.id,'assign-foreign-printer').run();
  }
});

test("customer display settings round trip, version conflicts and profile preservation", async () => {
  const profile = await newProfile('Customer display profile');
  const token = await start(profile);
  const original = await read(token, '/settings/customer-display');
  assert.equal(original.settings.enabled, false);
  assert.equal(original.settings.success_seconds, 6);
  const settings = {...original.settings, enabled:true, auto_launch:true,
    media:[{type:'image',url:'https://example.test/promotion.png'}], bank_qr:{[qr]:'https://example.test/bank.png'}};
  const save = (settings, version, expected=200) => write(token,'/settings/customer-display',{settings,version},expected,randomUUID(),'PUT');
  const result = await save(settings,original.version);
  assert.deepEqual((await read(token,'/context')).profile.config.customer_display,settings);
  assert.equal((await read(token,'/context')).capabilities.customer_display,true);
  await save({...settings,success_seconds:8},result.version,400);
  await save({...settings,media:[{type:'image',url:'file:///private'}]},result.version,400);
  await save({...settings,bank_qr:{[cash]:'https://example.test/wrong.png'}},result.version,400);
  await save(settings,original.version,409);
  await adminWrite('/profiles/'+profile.id,'PATCH',{config:profileConfig({})},200);
  assert.deepEqual((await read(token,'/context')).profile.config.customer_display,settings);
  const active = await prepare('SELECT config_json FROM pos_profiles WHERE id=?',profile.id).first('config_json');
  await prepare('UPDATE pos_profiles SET pending_config_json=? WHERE id=?',active,profile.id).run();
  const latest = await read(token,'/settings/customer-display');
  const revised = {...settings, success_seconds:7};
  await save(revised,latest.version);
  const pending = await prepare('SELECT pending_config_json FROM pos_profiles WHERE id=?',profile.id).first('pending_config_json');
  assert.deepEqual(JSON.parse(pending).customer_display,revised);
  const user='customer-display-staff';
  await account(user,'cafe','editor');
  await prepare("INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES('cafe',?,?)",profile.id,user).run();
  const staff=await start(profile,await login(user));
  await write(staff,'/settings/customer-display',{settings,version:latest.version},403,randomUUID(),'PUT');
});

test("customer display appearance validates and survives profile edits with URL-only images", async () => {
  const profile=await newProfile('Customer display branding'),token=await start(profile);
  const initial=await read(token,'/settings/customer-display');
  const appearance={primary:'#aabbcc',item_size:32,font_scale:1.2,body_font:'arimo',heading_font:'moul',order_position:'left',
    message_welcome:'Welcome to our café',logo_url:'https://example.test/logo.png',background_image_url:'https://example.test/background.jpg'};
  const put=(settings,version,code=200)=>write(token,'/settings/customer-display',{settings,version},code,randomUUID(),'PUT');
  const saved=await put({...initial.settings,appearance},initial.version);
  assert.equal(saved.settings.appearance.primary,'#AABBCC');assert.equal(saved.settings.appearance.item_size,32);
  assert.equal(saved.settings.appearance.message_welcome,appearance.message_welcome);
  for(const invalid of [{primary:'blue'},{item_size:999},{font_scale:0},{body_font:'external-font'},{logo_url:'data:image/png;base64,secret'},{background_image_url:'file:///private.png'}]) {
    await put({...saved.settings,appearance:{...saved.settings.appearance,...invalid}},saved.version,400);
  }
  await adminWrite('/profiles/'+profile.id,'PATCH',{config:profileConfig({})},200);
  assert.deepEqual((await read(token,'/context')).profile.config.customer_display.appearance,saved.settings.appearance);
  const raw=JSON.parse(await prepare('SELECT config_json FROM pos_profiles WHERE id=?',profile.id).first('config_json')).customer_display;
  assert.equal(raw.appearance.logo_url,appearance.logo_url);assert.equal(raw.appearance.background_image_url,appearance.background_image_url);
  assert.ok(!JSON.stringify(raw).includes('base64'));
  const latest=await read(token,'/settings/customer-display');
  const legacy={...latest.settings};delete legacy.appearance;
  assert.deepEqual((await put(legacy,latest.version)).settings.appearance,saved.settings.appearance);
  const beforeReset=await read(token,'/settings/customer-display');
  const reset=await put({...beforeReset.settings,appearance:{}},beforeReset.version);
  assert.equal(reset.settings.appearance.primary,'#124D42');assert.equal(reset.settings.appearance.logo_url,'');
});

test("customer display media upload validates format and business ownership", async () => {
  const profile=await newProfile('Customer display media');
  const token=await start(profile);
  const upload=async(bytes,type,expected=201)=>{
    const form=new FormData();form.set('file',new Blob([bytes],{type}),'display.png');
    const serialized=new Request('http://localhost'+prefix+'/settings/customer-display/media',{method:'POST',body:form});
    return status(await runtime.dispatchFetch(serialized.url,{
      method:'POST',headers:{authorization:'Bearer '+token,'content-type':serialized.headers.get('content-type')},body:await serialized.arrayBuffer()}),expected);
  };
  await upload(new TextEncoder().encode('This is not a PNG image'),'image/png',400);
  const png=Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aL1sAAAAASUVORK5CYII=','base64');
  const media=await upload(png,'image/png');
  const initial=await read(token,'/settings/customer-display');
  const settings={...initial.settings,enabled:true,media:[{type:'image',url:media.url,bytes:[1,2],base64:'secret',path:'C:/cache/local.png'}],bank_qr:{[qr]:media.url},appearance:{logo_url:media.url,background_image_url:media.url}};
  await write(token,'/settings/customer-display',{settings,version:initial.version},200,randomUUID(),'PUT');
  const row=await prepare('SELECT object_key FROM media WHERE id=?',media.url.split('/').at(-1)).first();
  assert.ok(row.object_key.includes('/customer-display/'));
  const config=JSON.parse(await prepare('SELECT config_json FROM pos_profiles WHERE id=?',profile.id).first('config_json')).customer_display;
  assert.deepEqual(config.media,[{type:'image',url:media.url}]);
  assert.equal(config.appearance.logo_url,media.url);
  for(const forbidden of ['base64','secret','C:/cache','"bytes"'])assert.ok(!JSON.stringify(config).includes(forbidden));
  await prepare("INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES('cd-foreign','other','other/foreign.png','qr.png','image/png',68)").run();
  const fresh=await read(token,'/settings/customer-display');
  await write(token,'/settings/customer-display',{settings:{...settings,media:[{type:'image',url:'/media/cd-foreign'}]},version:fresh.version},400,randomUUID(),'PUT');
  await write(token,'/settings/customer-display',{settings:{...settings,appearance:{logo_url:'/media/cd-foreign'}},version:fresh.version},400,randomUUID(),'PUT');
});

test("register thermal receipt settings round trip and survive profile edits", async () => {
  const series = await adminWrite("/document-series", "POST", {
    name: "Thermal receipt tests", table_name: "sales", template: "TEST-", reset: "continues", digits: 6,
  });
  const profile = await newProfile("Thermal receipt test", {sale_series_id:series.id});
  const token = await start(profile);
  const receipt = { template_id: "pos_receipt", paper_mm: 58, header_font: "kh_muol",
    heading: "ហាងនំប៉័ង", footer: "សូមអរគុណ!", request_bill_copies: 1, close_sale_copies: 2 };
  const put = (body, code) => write(token, "/settings/pos-receipt", body, code, randomUUID(), "PUT");
  await put({ ...receipt, paper_mm: 75 }, 400);
  await put({ ...receipt, close_sale_copies: 0 }, 400);
  const user = "thermal-receipt-staff";
  await account(user, "cafe", "editor");
  await prepare("INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES ('cafe',?,?)", profile.id, user).run();
  const staff = await start(profile, await login(user));
  await write(staff, "/settings/pos-receipt", receipt, 403, randomUUID(), "PUT");
  assert.deepEqual((await put(receipt, 200)).pos_receipt, receipt);
  assert.deepEqual((await read(token, "/context")).profile.config.pos_receipt, receipt);
  await adminWrite("/profiles/" + profile.id, "PATCH", { config: profileConfig({}) }, 200);
  assert.deepEqual((await read(token, "/context")).profile.config.pos_receipt, receipt);
  const previousLogo = await prepare("SELECT logo_url FROM businesses WHERE id='cafe'").first("logo_url");
  try {
    await prepare("UPDATE businesses SET logo_url=? WHERE id='cafe'", "https://media.test/bakery-logo.png").run();
    assert.equal((await read(token,"/context")).profile.config.receipt_logo_url, "https://media.test/bakery-logo.png");
  } finally {
    await prepare("UPDATE businesses SET logo_url=? WHERE id='cafe'", previousLogo).run();
  }
  const header = {business_name_km:"ហាងនំប៉័ង", business_name_en:"Bread House", khmer_size_pt:18,
    draft_title:"ពង្រាង · DRAFT", paid_title:"បង្កាន់ដៃ · Receipt", title_font:"battambang", title_size_pt:12,
    summary_labels:{total:"Grand total",change:"Change due",discount:"Menu savings",billDiscount:"Order savings"}, show_secondary_total:true, show_exchange_rate:true, total_divider_top:true, total_divider_bottom:false,
    rate_in_secondary_currency:false, summary_margin_percent:35, show_bill_note:true, receipt_number_code:"qr", bank_qr_width_mm:30, bank_qr_height_mm:26,
    show_business_name:false, show_logo:false, logo_position:"left", logo_width_mm:24, logo_height_mm:10, address:"12 Main Street", phone:"012 345 678", vatin:"VAT-123"};
  const items = {titles:{number:"ល.រ.",amount:"Amount due"},widths:{number:7,description:42,quantity:10,price:15,discount:15,amount:18},
    hidden_columns:["number"],hidden_details:["modifiers","free"],header_background:true,
    header_border_top:false,header_border_bottom:true,item_divider:true,header_font:"kh_muol",item_font:"battambang",
    header_size_pt:10,item_size_pt:9};
  const cell = {field:"date",label:"កាលបរិច្ឆេទ",label_align:"left",value_align:"right",stacked:true,format:"date"};
  const bill_info = {equal_label_widths:true,column_widths:[45,15,30],cells:[[cell,null],[null,{...cell,field:"total",format:"amountOnly"}],[{...cell,field:"timeIn",format:"dateTime"},{...cell,field:"timeOut",format:"time12"}],[{...cell,field:"closedBy",format:"standard"},null],[{...cell,field:"saleType",format:"standard"},{...cell,field:"deliveryCompany",format:"standard"}]]};
  const branded = {...receipt, ...header, items, bill_info};
  const english = {...receipt, template_name:"Receipt EN", product_language:"en", show_business_name:true};
  const bilingual = {...branded, template_name:"Receipt KH", product_language:"km", variants:[english]};
  assert.deepEqual((await put(bilingual,200)).pos_receipt,bilingual);
  await put({...bilingual,variants:[english,english]},400);
  await put({...bilingual,variants:[{...english,product_language:"xx"}]},400);
  await put({...bilingual,variants:[{...english,paper_mm:75}]},400);
  await put({...branded, template_name:"", product_language:"default",variants:[]},200);
  Object.assign(branded,{template_name:"",product_language:"default",variants:[]});
  for (const invalidItems of [null,{titles:{tax:"VAT"}},{titles:{amount:3}},{titles:{price:"x".repeat(41)}},{widths:{price:0}},{widths:{tax:10}},
    {hidden_details:["other"]},{hidden_columns:["amount"]},{item_font:"unknown"},{header_size_pt:5},
    {item_size_pt:19},{header_background:"yes"},{header_border_top:null},{header_border_bottom:0},{item_divider:"yes"}]) {
    await put({...branded,items:invalidItems},400);
  }
  assert.deepEqual((await put(branded, 200)).pos_receipt, branded);
  for (const cells of [[],[[]],[[null],[null,null]],[Array(4).fill(null)],Array(9).fill([null]),
    [[{...cell,field:"unknown"}]],[[{...cell,field:"table"}]],[[{...cell,field:"timeOut",format:"amountOnly"}]],[[{...cell,label_align:"bottom"}]],
    [[{...cell,stacked:1}]],[[{...cell,label:"a".repeat(61)}]]]) {
    await put({...branded,bill_info:{cells}},400);
  }
  await put({...branded, khmer_size_pt:31},400);
  await put({...branded, logo_position:"right"},400);
  await put({...branded,title_font:"missing"},400);
  await put({...branded,title_size_pt:31},400);
  await put({...branded,draft_title:"x".repeat(101)},400);
  await put({...branded,bill_info:{...bill_info,equal_label_widths:"true"}},400);
  await put({...branded, logo_width_mm:0},400);
  await put({...branded, logo_height_mm:61},400);
  await put({...branded, show_logo:"false"},400);
  await put({...branded, show_business_name:"false"},400);
  await put({...branded, phone:"1".repeat(81)},400);
  assert.deepEqual((await put(receipt, 200)).pos_receipt, branded);
  assert.deepEqual((await read(token,"/context")).profile.config.pos_receipt, branded);
  const resized = await put({...receipt,bill_info:{cells:[[null]]}},200);
  assert.deepEqual(resized.pos_receipt.bill_info.cells,[[null]]);
  assert.deepEqual(resized.pos_receipt.bill_info.column_widths,[45,15,30]);
  assert.equal(resized.pos_receipt.bill_info.equal_label_widths,true);
  for (const widths of [null,[30,30],[0,30,30],[30,61,30],[30.5,30,30]]) {
    await put({...branded,bill_info:{...bill_info,column_widths:widths}},400);
  }
  const shown = await put({...receipt,items:{hidden_columns:[]}},200);
  assert.deepEqual(shown.pos_receipt.items,{...items,hidden_columns:[]});
  const resetTitle = await put({...receipt,items:{titles:{amount:""}}},200);
  assert.deepEqual(resetTitle.pos_receipt.items.titles,{number:"ល.រ.",amount:""});
  const auto = await put({...receipt,items:{header_size_pt:null,item_size_pt:null}},200);
  assert.equal(auto.pos_receipt.items.header_size_pt ?? null,null);
  assert.equal(auto.pos_receipt.items.item_size_pt ?? null,null);
  assert.equal(auto.pos_receipt.items.item_font,"battambang");
  const logo = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jIp8AAAAASUVORK5CYII=";
  await put({...branded,summary_labels:{tax:"Sales tax"}},400);
  await put({...branded,summary_labels:{total:"x".repeat(61)}},400);
  await put({...branded,show_secondary_total:1},400);
  await put({...branded,total_divider_top:1},400);
  await put({...branded,total_divider_bottom:"yes"},400);
  await put({...branded,show_exchange_rate:"yes"},400);
  await put({...branded,rate_in_secondary_currency:null},400);
  assert.deepEqual((await put({...receipt,summary_labels:{change:""}},200)).pos_receipt.summary_labels,
    {total:"Grand total",change:"",discount:"Menu savings",billDiscount:"Order savings"});
  await put({...branded,summary_margin_percent:51},400);
  await put({...branded,show_bill_note:1},400);
  await put({...branded,receipt_number_code:"qrcode"},400);
  await put({...branded,bank_qr_width_mm:0},400);
  await put({...branded,bank_qr_height_mm:61},400);
  await put({...branded,bank_qr_png:"bad"},400);
  const images = (await put({...branded,bank_qr_png:logo,logo_png:logo},200)).pos_receipt;
  assert.match(images.bank_qr_url,/^http:\/\/localhost\/media\/rimg_/);assert.equal(images.bank_qr_png,undefined);
  assert.equal(images.logo_url,images.bank_qr_url);assert.equal(images.logo_png,undefined);
  assert.equal((await put(receipt,200)).pos_receipt.bank_qr_url,images.bank_qr_url);
  const cleared = (await put({...receipt,bank_qr_png:null},200)).pos_receipt;
  assert.equal(cleared.bank_qr_url,undefined);
  assert.equal(cleared.logo_url,images.logo_url);
  assert.equal((await put(receipt,200)).pos_receipt.logo_url,images.logo_url);
  await put({...branded,logo_png:"broken"},400);
  assert.equal((await read(token,"/context")).profile.config.pos_receipt.logo_url,images.logo_url);
  assert.equal((await put({...branded,logo_png:null},200)).pos_receipt.logo_url,undefined);
  const reset = await put({...branded,business_name_en:"",khmer_size_pt:null,logo_width_mm:null,logo_height_mm:null},200);
  assert.equal(reset.pos_receipt.logo_width_mm,undefined);
  assert.equal(reset.pos_receipt.logo_height_mm,undefined);
  assert.equal(reset.pos_receipt.business_name_en,"");
  assert.equal(reset.pos_receipt.khmer_size_pt ?? null,null);
  const changed = await put({...bilingual,expected_variants_version:0},200);
  assert.equal(changed.pos_receipt.variants_version,1);
  await put({...bilingual,expected_variants_version:0},409);
});

test('sales dashboard reconciles currencies, discounts, reversals, live bills and scoped review records', async () => {
  const f = await saleTypeFixture('dashboard-fixture');
  const profile = await f.profile('Dashboard register');
  const other = await f.profile('Other register');
  const day = '2026-11-18';
  const now = day + 'T05:00:00.000Z';
  async function sale(id, changes = {}) {
    const data = { id: 'dash-' + id, business_id: f.business, branch_id: f.branch, profile_id: profile.id,
      status: 'paid', business_date: day, currency: 'USD', secondary_exchange_rate: '4000', tax_mode: 'exclusive', tax_rate_bps: 1000,
      subtotal_minor: 1000, discount_minor: 200, tax_minor: 80, tax_1_amount: 80, total_minor: 881, tip_minor: 50,
      customer_id: 'walk-in', customer_name: 'Guest', receipt_json: '{}', created_at: now, updated_at: now, settled_at: now,
      created_by: f.owner, updated_by: f.owner, settled_by: f.owner, guest_cover: 2, ...changes };
    const keys = Object.keys(data); await prepare(`INSERT INTO sales(${keys.join(',')}) VALUES (${keys.map(() => '?').join(',')})`, ...Object.values(data)).run();
    return data;
  }
  async function line(id, bill, subtotal, discount = 0, extra = {}) {
    const data = { id, sale_id: bill.id, line_number: 1, product_id: f.product, product_name: 'Coffee', quantity: 1,
      unit_price_minor: Math.abs(subtotal), price_list_id: 'normal', modifiers_json: '[]', subtotal_minor: subtotal,
      discount_minor: discount, tax_minor: 0, total_minor: subtotal - discount, allow_discount: 1, ...extra };
    await prepare(`INSERT INTO sale_products(${Object.keys(data).join(',')}) VALUES (${Object.keys(data).map(() => '?').join(',')})`, ...Object.values(data)).run();
  }
  async function payment(id, bill, amount, currency = bill.currency, extra = {}) {
    const data = { id, sale_id: bill.id, line_number: 1, payment_type_id: f.tender(1).payment_type_id, payment_type_name: 'Cash', payment_kind: 'cash', currency,
      entry_type: amount < 0 ? bill.reverses_sale_id ? 'reversal' : 'change' : 'tender', amount_minor: amount, ...extra };
    await prepare(`INSERT INTO sale_payments(${Object.keys(data).join(',')}) VALUES (${Object.keys(data).map(() => '?').join(',')})`, ...Object.values(data)).run();
  }
  const a = await sale('a');
  await line('dash-line-a1', a, 600);
  await line('dash-line-a2', a, 400, 100, { line_number: 2, base_price_override_minor: 400, price_change_reason: 'Manager price' });
  await line('dash-line-free', a, 0, 0, { line_number: 3, is_free: 1, free_reason: 'Service recovery' });
  await line('dash-line-void', a, 900, 0, { line_number: 4, status: 'void', void_reason: 'Wrong item' });
  await payment('dash-payment-a1', a, 1000);
  await payment('dash-payment-a2', a, -69, 'USD', { line_number: 2 });
  const b = await sale('b', { profile_id: other.id, currency: 'KHR', secondary_exchange_rate: '0.00025', subtotal_minor: 8000, discount_minor: 0, tax_minor: 0, tax_1_amount: 0, total_minor: 8000, tip_minor: 0, guest_cover: null });
  await line('dash-line-b', b, 8000, 0, { quantity: 0.5 }); await payment('dash-payment-b', b, 8000);
  const original = await sale('original', { business_date: '2026-11-17', subtotal_minor: 300, discount_minor: 30, tax_minor: 27, tax_1_amount: 27, total_minor: 297, tip_minor: 0, guest_cover: null });
  await line('dash-line-original', original, 300, 30); await payment('dash-payment-original', original, 297);
  const reversal = await sale('reverse', { reverses_sale_id: original.id, subtotal_minor: -300, discount_minor: -30, tax_minor: -27, tax_1_amount: -27, total_minor: -297, tip_minor: 0, guest_cover: null, reason: 'Returned order' });
  await line('dash-line-reverse', reversal, -300, -30, { quantity: -1 }); await payment('dash-payment-reverse', reversal, -297);
  const open = await sale('open', { status: 'open', business_date: '2026-11-15', settled_at: null, settled_by: null });
  await payment('dash-payment-cancelled', open, 931, 'USD', { cancelled_at_revision: 2 });
  await prepare("INSERT INTO pos_sale_reopens(sale_id,paid_revision,reopened_at,reopened_by,reason,paid_snapshot_json) VALUES (?,1,?,?,'Fix bill','{}')", open.id, now, f.owner).run();
  await sale('merged', { status: 'cancelled', reason: 'Merge bill into dash-a', settled_at: null });
  await sale('cancelled', { status: 'cancelled', reason: 'Customer left', settled_at: null });
  await prepare(`INSERT INTO cashier_shifts(id,business_id,branch_id,profile_id,opened_at,opened_by,closed_at,closed_by,payment_types_json,business_date)
    VALUES ('dash-closed',?,?,?, ?,?, ?,?,'[]',?)`, f.business, f.branch, profile.id, day + 'T01:00:00Z', f.owner, day + 'T04:00:00Z', f.owner, day).run();
  await prepare(`INSERT INTO cashier_shifts(id,business_id,branch_id,profile_id,opened_at,opened_by,payment_types_json,business_date)
    VALUES ('dash-active',?,?,?, ?,?,'[]',?)`, f.business, f.branch, profile.id, now, f.owner, day).run();
  await prepare("INSERT INTO cashier_shift_closing_counts(shift_id,payment_type_id,payment_type_name,currency,expected_minor,declared_minor,note) VALUES ('dash-closed',?,'Cash','USD',1000,900,'Recount needed')", f.tender(1).payment_type_id).run();
  await prepare("INSERT INTO cash_floats(id,shift_id,payment_type_id,currency,kind,amount_minor,reason,created_at,created_by) VALUES ('dash-cash','dash-closed',?,'USD','cash_out',100,'Supplies',?,?)", f.tender(1).payment_type_id, now, f.owner).run();
  const path = '/dashboard?from=' + day + '&to=' + day;
  const get = (suffix = '', expected = 200) => adminWrite(path + suffix, 'GET', undefined, expected, f.token);
  const report = await get();

  assert.deepEqual(report.summary, { gross_minor: 1200, discounts_minor: 200, refunds_minor: 270, net_minor: 730, tax_minor: 53,
    tips_minor: 50, currency_rounding_minor: 0, rounding_minor: 1, collected_minor: 834, completed_count: 2, refund_count: 1, guests: 2, covered_bills: 1, average_minor: 500, conversion_rounding_minor: 0 });
  assert.equal(report.previous.net_minor, 270);
  assert.deepEqual(report.tax_breakdown, [{ name: '', rate: 10, slot: 1, amount_minor: 53 }]);
  assert.deepEqual(report.daily_trend, [{ label: day, net_minor: 730, count: 2, previous_minor: 270, previous_count: 1 }]);
  const mtd = await adminWrite('/dashboard', 'GET', undefined, 200, f.token);
  assert.equal(mtd.meta.from, mtd.meta.today.slice(0, 8) + '01');
  assert.equal(mtd.meta.to, mtd.meta.today);
  assert.equal(mtd.daily_trend.length, Number(mtd.meta.today.slice(8)));
  assert.equal(report.trend[12].net_minor, 730);
  assert.equal(report.trend.reduce((sum, row) => sum + row.net_minor, 0), 730);
  for (const key of ['products', 'categories', 'revenue_groups', 'branches', 'cashiers', 'sale_types']) assert.equal(report.breakdowns[key].reduce((sum, row) => sum + row.net_minor, 0), 730, key);
  assert.equal(report.breakdowns.products.reduce((sum, row) => sum + row.quantity, 0), 2.5);
  assert.equal(report.breakdowns.payments[0].net_minor, 834);
  assert.equal(report.live.open_count, 1); assert.equal(report.live.outstanding_minor, 881);
  assert.equal(report.live.oldest[0].id, open.id); assert.equal(report.live.shifts.length, 1);
  assert.deepEqual(report.controls, { reversals: 1, cancelled: 1, merged: 1, voids: 1, complimentary: 1, overrides: 1, reopened: 1, cash: 1, variance: 1 });
  const scoped = await get('&profile_id=' + other.id); assert.equal(scoped.summary.net_minor, 200); assert.equal(scoped.live.open_count, 0);
  assert.deepEqual(scoped.tax_breakdown, []);
  await prepare('UPDATE sales SET tax_1_amount=60,tax_2_amount=20,tax_rule_json=? WHERE id=?',
    JSON.stringify({ tax_1_name: 'VAT', tax_1_rate: 7.5, tax_2_name: 'Service tax', tax_2_rate: 2.5 }), a.id).run();
  const withTaxes = await get();
  assert.equal(withTaxes.tax_breakdown.reduce((sum, tax) => sum + tax.amount_minor, 0), withTaxes.summary.tax_minor);
  assert.ok(withTaxes.tax_breakdown.some(tax => tax.name === 'VAT' && tax.rate === 7.5 && tax.amount_minor === 60));
  assert.ok(withTaxes.tax_breakdown.some(tax => tax.name === 'Service tax' && tax.rate === 2.5 && tax.amount_minor === 20));
  assert.equal((await get('&comparison=off')).previous, null);
  const empty = await adminWrite('/dashboard?from=2025-01-01&to=2025-01-01', 'GET', undefined, 200, f.token); assert.equal(empty.summary.net_minor, 0); assert.equal(empty.live.open_count, 1);
  for (const kind of Object.keys(report.controls)) {
    const review = await adminWrite('/dashboard/review?from=' + day + '&to=' + day + '&kind=' + kind, 'GET', undefined, 200, f.token);
    assert.equal(review.total, 1, kind);
    if (kind === 'variance') assert.equal(review.rows[0].amount_minor, -100);
  }
  const detail = await adminWrite('/dashboard/sales/' + open.id, 'GET', undefined, 200, f.token);
  assert.equal(detail.payments.length, 0); assert.equal(detail.reopens.length, 1);
  await adminWrite('/dashboard/sales/' + open.id + '?profile_id=' + other.id, 'GET', undefined, 404, f.token);
  const sales = await adminWrite('/sales?business_date_from=' + day + '&business_date_to=' + day + '&profile_id=' + other.id + '&sort_by=activity_at', 'GET', undefined, 200, f.token);
  assert.deepEqual(sales.sales.map(row => row.id), [b.id]);
  // In-range unpaid bills (even with payments/guest covers) must not leak into KPIs.
  // Move the existing reopened bill into the selected period to cover that case too.
  await prepare('UPDATE sales SET business_date=? WHERE id=?', day, open.id).run();
  for (const businessDate of [day, '2026-11-17']) {
    for (const pendingStatus of ['open', 'submitted', 'bill_requested']) {
      const key = 'pending-' + businessDate + '-' + pendingStatus;
      const pending = await sale(key, { status: pendingStatus, business_date: businessDate, settled_at: null, settled_by: null,
        subtotal_minor: 100000, discount_minor: 0, tax_minor: 10000, tax_1_amount: 10000, total_minor: 110000, tip_minor: 500, guest_cover: 99 });
      await line(key + '-line', pending, 100000);
      await payment(key + '-payment', pending, 110500);
    }
  }
  const closedOnly = await get();
  for (const key of ['summary', 'previous', 'daily_trend', 'tax_breakdown', 'breakdowns']) {
    assert.deepEqual(closedOnly[key], withTaxes[key], 'Unpaid bills excluded from ' + key);
  }
  assert.equal(closedOnly.live.open_count, 7);
  await get('&branch_id=other-branch', 404);
  for (const query of ['from=2026-02-30', 'from=2024-01-01&to=2026-01-01', 'from=2026-12-01&to=2026-11-01', 'comparison=bad']) await adminWrite('/dashboard?' + query, 'GET', undefined, 400, f.token);
  await status(await request(setup + path, null), 401);
  await adminWrite('/dashboard/sales/' + a.id, 'GET', undefined, 404, admin);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"sellingOverview\"]' WHERE id=?", f.business).run();
  for (const suffix of ['/dashboard', '/dashboard/review?kind=cash', '/dashboard/sales/' + a.id]) await adminWrite(suffix, 'GET', undefined, 403, f.token);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[]' WHERE id=?", f.business).run();
  await account('dashboard-editor', f.business, 'editor');
  const editor = (await status(await request('/api/auth/login', null, 'POST', { email: emailFor('dashboard-editor'), passwordProof: proofFor(emailFor('dashboard-editor')), authVersion: version }), 200)).token;
  await adminWrite('/dashboard', 'GET', undefined, 403, editor);
  await sale('invalid-rate', { currency: 'KHR', secondary_exchange_rate: '', subtotal_minor: 1000, discount_minor: 0, tax_minor: 0, total_minor: 1000, tip_minor: 0, guest_cover: null });
  const incomplete = await get(); assert.equal(incomplete.meta.incomplete_sales, 1); assert.equal(incomplete.summary.net_minor, 730); assert.equal(incomplete.summary.completed_count, 3);
});

test('sales dashboard keyset paging includes every bill across business dates', async (t) => {
  const f = await saleTypeFixture('dashboard-paging');
  const profile = await f.profile('Paging register');
  await prepare(`WITH RECURSIVE numbers(n) AS (SELECT 1 UNION ALL SELECT n+1 FROM numbers WHERE n<606)
    INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,
      tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,
      created_at,updated_at,settled_at,created_by,updated_by,settled_by)
    SELECT 'dashboard-page-'||printf('%04d',607-n),?,?,?,'paid',CASE WHEN n%2=0 THEN '2006-11-18' ELSE '2006-11-17' END,
      'USD','4000','disabled',0,1,0,1,'walk-in','Guest','{}','2006-11-18T01:00:00Z','2006-11-18T01:00:00Z',
      '2006-11-18T01:00:00Z',?,?,? FROM numbers`, f.business, f.branch, profile.id, f.owner, f.owner, f.owner).run();
  await prepare(`INSERT INTO sale_products(id,sale_id,line_number,product_id,product_name,price_list_id,modifiers_json,
    quantity,unit_price_minor,subtotal_minor,tax_minor,total_minor)
    SELECT id||'-line',id,1,?,'Coffee','normal','[]',1,1,1,0,1 FROM sales WHERE business_id=?`, f.product, f.business).run();
  await prepare(`INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor)
    SELECT id||'-pay',id,1,?,'Cash','cash','USD','tender',1 FROM sales WHERE business_id=?`, f.tender(1).payment_type_id, f.business).run();
  const report = await adminWrite('/dashboard?from=2006-11-18&to=2006-11-18', 'GET', undefined, 200, f.token);
  assert.equal(report.summary.completed_count, 303); assert.equal(report.previous.completed_count, 303);
  assert.equal(report.summary.net_minor, 303); assert.equal(report.previous.net_minor, 303);
  assert.equal(report.breakdowns.products[0].net_minor, 303); assert.equal(report.summary.conversion_rounding_minor, 0);
  const range = await adminWrite('/dashboard?from=2006-11-17&to=2006-11-18&comparison=off', 'GET', undefined, 200, f.token);
  assert.equal(range.summary.completed_count, 606); assert.equal(range.trend.length, 2);
  assert.deepEqual(range.trend.map(row => row.net_minor), [303, 303]);
  const measure = async (path, body) => {
    const response = await request(setup + path, f.token, body ? "POST" : "GET", body, undefined, { "x-test-d1-reads": "1" });
    assert.equal(response.headers.get("cache-control"), "private, no-store");
    return { body: await status(response, 200), cache: response.headers.get("x-report-cache"),
      reads: Number(response.headers.get("x-test-rows-read")), statements: Number(response.headers.get("x-test-statements")) };
  };
  const compare = (name, cold, warm) => {
    assert.equal(cold.cache, "MISS", name);
    assert.equal(warm.cache, "HIT", name);
    assert.ok(warm.reads < cold.reads && warm.statements < cold.statements, name);
    t.diagnostic(`${name}: ${cold.reads} -> ${warm.reads} D1 rows, ${cold.statements} -> ${warm.statements} statements`);
  };
  const dates = '?from=2006-11-17&to=2006-11-18';
  const path = '/reports/sale-transaction' + dates;
  const first = await measure(path + '&page_size=10');
  const second = await measure(path + '&page=2&page_size=10');
  compare('Transaction report, next page', first, second);
  assert.notEqual(first.body.rows[0].id, second.body.rows[0].id);
  const exported = await measure(path + '&output=export&sort_dir=asc');
  assert.equal(exported.cache, 'HIT');
  assert.equal(exported.body.rows.length, 606);
  assert.equal(first.body.meta.generated_at, exported.body.meta.generated_at);
  compare('Shared filter options', await measure('/reports/top-sale/options'), await measure('/reports/sale-analytics/options'));
  const salesList = await measure('/sales?page_size=25');
  compare('Admin sales list', salesList, await measure('/sales?page_size=25'));
  const pivot = { filters: { from: '2006-11-17', to: '2006-11-18' },
    layout: { rows: ['product'], columns: ['date'], measures: ['total_minor'], mode: 'subcolumns', rowTotals: true, columnTotals: true } };
  compare('Analytics pivot', await measure('/reports/sale-analytics/query', pivot), await measure('/reports/sale-analytics/query', pivot));
  const dashboard = await measure('/dashboard' + dates);
  compare('Sales dashboard', dashboard, await measure('/dashboard?to=2006-11-18&from=2006-11-17'));
  await prepare(`INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,
    tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by)
    SELECT 'report-cache-later-sale',business_id,branch_id,profile_id,'paid','2006-11-19',currency,secondary_exchange_rate,
      tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by
    FROM sales WHERE id='dashboard-page-0001'`).run();
  assert.equal((await measure(path)).cache, 'HIT', 'a later sale leaves this completed period reusable');
  const newSaleList = await measure('/sales?page_size=25');
  assert.equal(newSaleList.cache, 'MISS'); assert.equal(newSaleList.body.total, 607);
  assert.ok(newSaleList.reads < 606, 'refreshing the first 25 bills does not recount the complete history');
  t.diagnostic(`Sales list after a new bill: ${salesList.reads} -> ${newSaleList.reads} rows`);
  assert.equal((await measure('/reports/sale-analytics/query', pivot)).cache, 'HIT');
  const afterCheckout = await measure('/dashboard' + dates);
  assert.equal(afterCheckout.cache, 'MISS', 'the dashboard also contains live figures');
  assert.deepEqual(afterCheckout.body.summary, dashboard.body.summary);
  assert.deepEqual(afterCheckout.body.breakdowns, dashboard.body.breakdowns);
  assert.ok(afterCheckout.reads < dashboard.reads / 10, 'a later checkout skips the completed-period scan');
  t.diagnostic(`Dashboard after a later checkout: ${dashboard.reads} -> ${afterCheckout.reads} D1 rows`);
  await prepare("UPDATE sales SET business_date='2006-11-17' WHERE id='report-cache-later-sale'").run();
  const backdated = await measure(path);
  assert.equal(backdated.cache, 'MISS');
  assert.equal(backdated.body.pagination.total, 607);
  assert.equal((await measure('/dashboard' + dates)).body.summary.completed_count, 607);
  await prepare("UPDATE sales SET business_date='2006-11-19' WHERE id='report-cache-later-sale'").run();
  assert.equal((await measure(path)).body.pagination.total, 606, 'moving the sale out invalidates the old day');
  await prepare("UPDATE sale_products SET product_name='Renamed line' WHERE id='dashboard-page-0001-line'").run();
  assert.equal((await measure(path)).cache, 'MISS');
  const changed = await measure('/reports/sale-analytics/query', pivot);
  assert.equal(changed.cache, 'MISS');
  assert.equal((await measure('/reports/sale-analytics/query', pivot)).cache, 'HIT');
  const today = report.meta.today;
  const yesterday = new Date(Date.parse(today) - 86400000).toISOString().slice(0, 10);
  await prepare("UPDATE sales SET business_date=? WHERE business_id=? AND id LIKE 'dashboard-page-%'", yesterday, f.business).run();
  const rollingPath = '/dashboard?comparison=off&from=' + yesterday + '&to=' + today;
  const rolling = await measure(rollingPath);
  await prepare(`INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,
    tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by)
    SELECT 'report-cache-todays-sale',business_id,branch_id,profile_id,'paid',?,currency,secondary_exchange_rate,
      tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by
    FROM sales WHERE id='report-cache-later-sale'`, today).run();
  const rollingUpdated = await measure(rollingPath);
  assert.equal(rollingUpdated.cache, 'MISS');
  assert.deepEqual(rollingUpdated.body.daily_trend.map(row => row.count), [606, 1]);
  assert.equal(rollingUpdated.body.summary.net_minor, rolling.body.summary.net_minor + 1);
  assert.equal(rollingUpdated.body.breakdowns.products[0].quantity, 606);
  t.diagnostic(`Dashboard spanning yesterday and today after a sale: ${rolling.reads} -> ${rollingUpdated.reads} D1 rows`);
  assert.ok(rollingUpdated.reads < rolling.reads / 10 && rollingUpdated.reads < 400);
});

async function saleTypeFixture(business) {
  const branch=business+"_branch",category=business+"_category",product=business+"_product";
  await db.batch([
    prepare("INSERT INTO businesses(id,name,slug,currency,timezone,disabled_control_pages_json) VALUES (?,?,?,'USD','Asia/Phnom_Penh','[]')",business,business,business),
    prepare("INSERT INTO branches(id,business_id,slug,name,is_default) VALUES (?,?,'sale-types','Sale types',0)",branch,business),
    prepare("INSERT INTO categories(id,business_id,name,slug) VALUES (?,?,'Food','food')",category,business),
    prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents) VALUES (?,?,?,'Coffee','coffee',2)",product,business,category),
    prepare("INSERT INTO price_lists(id,business_id,name,is_normal) SELECT ?,?,'Normal Rate',1 WHERE NOT EXISTS (SELECT 1 FROM price_lists WHERE business_id=? AND is_normal=1)",business+"_normal",business,business),
  ]);
  const owner=business+"-owner";
  await account(owner,business,"owner");
  const token=(await status(await request("/api/auth/login",null,"POST",{
    email:emailFor(owner),passwordProof:proofFor(emailFor(owner)),authVersion:version,
  }),200)).token;
  const manage=async(method="GET",body,expected=200,who=token)=>status(await request(setup+"/sale-types",who,method,body),expected);
  const payment=await adminWrite("/payment-types","POST",{name:"Cash USD",payment_type_group:"Cash",currency:"USD"},201,token);
  const series=Object.fromEntries((await prepare("SELECT id,table_name FROM document_series WHERE business_id=?",business).all()).results.map(row=>[({working_days:"working_day_series_id",cashier_shifts:"cashier_shift_series_id",sales:"sale_series_id"})[row.table_name],row.id]));
  const deliveryList=await adminWrite("/delivery-companies","GET",undefined,200,token);
  const deliveryCompany=(await adminWrite("/delivery-companies","POST",{revision:deliveryList.revision,name:"Test delivery"},201,token)).delivery_company;
  const settings={...series,default_delivery_company:deliveryCompany.id,table_mode:"disabled",payment_types:[{id:payment.id,currency:"USD",allow_cash_float:false}],default_payment_type_id:payment.id};
  const profile=async(name,config={})=>adminWrite("/profiles","POST",{name,branch_id:branch,config:{...settings,...config}},201,token);
  const discovery=await login(owner,business);
  const options=()=>adminWrite("/profile-options","GET",undefined,200,token);
  const patch=async(saved,changes,expected=200)=>adminWrite("/profiles/"+saved.id,"PATCH",{config:{...saved.config,...changes}},expected,token);
  const line={product_id:product,quantity:1};
  const tender=amount=>({payment_type_id:payment.id,currency:"USD",amount_minor:amount});
  return {business,branch,product,owner,token,manage,profile,discovery,options,patch,line,tender,settings,deliveryCompany};
}

test("direct POS sales commit atomically and notify other tills on the same profile", async () => {
  const f = await saleTypeFixture("direct-pos-sales");
  const profile = await f.profile("Counter");
  const writer = await start(profile, f.discovery);
  const reader = await start(profile, f.discovery);
  const other = await start(await f.profile("Other counter"), f.discovery);
  const WebSocket = require("ws");
  const url = new URL(prefix + "/online-orders/ws", await runtime.ready);
  url.protocol = "ws:";
  const sockets = [reader, other].map(token =>
    new WebSocket(url, { headers: { authorization: "Bearer " + token } }));
  try {
    await Promise.all(sockets.map(socket => new Promise((resolve, reject) => {
      socket.once("open", resolve);
      socket.once("error", reject);
    })));
    const foreignEvents = [];
    sockets[1].on("message", event => foreignEvents.push(event));
    const context = await read(writer, "/context");
    assert.equal(context.capabilities.direct_sale_checkout, true);
    const catalog = await read(writer, "/catalog");
    const product = catalog.products.find(row => row.id === f.product);
    const total = product.price_minor;
    assert.ok(total > 1);
    const id = randomUUID();
    const path = "/sales/" + id + "/submit";
    const bill = {
      lines: [f.line],
      expected_total_minor: total,
      expected_currency: "USD",
      expected_context: { business_date: context.local_date, working_day_id: null, shift_id: null },
    };
    await write(writer, path, { ...bill, settlement: { payments: [f.tender(1)] } }, 409);
    await read(reader, "/sales/" + id, 404);

    const event = new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error("Sale notification timed out")), 5000);
      sockets[0].once("message", value => {
        clearTimeout(timeout);
        resolve(JSON.parse(value.toString()));
      });
    });
    const key = randomUUID();
    const checkout = { ...bill, settlement: { payments: [f.tender(total)] } };
    const paid = await write(writer, path, checkout, 201, key);
    assert.deepEqual(await event, { type: "sale.changed", profile_id: profile.id, branch_id: f.branch });
    assert.equal(paid.status, "paid");
    assert.equal(paid.branch_id, f.branch);
    assert.ok(paid.document_number);
    assert.equal(paid.payments.length, 1);
    assert.deepEqual(await write(writer, path, checkout, 201, key), paid);
    assert.deepEqual(await read(reader, "/sales/" + id), paid);
    assert.deepEqual(foreignEvents, []);

    const held = await write(writer, "/sales", bill);
    assert.equal(held.status, "open");
    const seen = await read(reader, "/sales/" + held.id);
    const submitted = await write(reader, "/sales/" + held.id + "/submit",
      { ...bill, hosted_revision: seen.revision, request_bill: true }, 200);
    assert.equal(submitted.status, "bill_requested");
    assert.ok(submitted.document_number);
    await write(writer, "/sales/" + held.id + "/submit",
      { ...bill, hosted_revision: held.revision }, 409);

    const table = "direct-pos-table";
    const group = "direct-pos-group";
    await db.batch([
      prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Floor')",
        group, f.business, f.branch),
      prepare(`INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token)
        VALUES (?,?,?,?,'A','Table A','direct-pos-public')`, table, f.business, f.branch, group),
    ]);
    const tableProfile = await f.profile("Dining", { table_mode: "optional", table_group_ids: [group] });
    const dining = await start(tableProfile, f.discovery);
    const first = await write(dining, "/sales/" + randomUUID() + "/submit", { ...bill, table_id: table });
    const second = await write(dining, "/sales/" + randomUUID() + "/submit", {
      ...bill, table_id: table, additional_table_bill: true,
    });
    const print = "/sales/" + table + "/request-table-bills";
    const bills = [first, second].map(({ id, revision }) => ({ id, revision }));
    await write(dining, print, { bills: [bills[0], { ...bills[1], revision: 9 }],
      expected_context: bill.expected_context }, 409);
    assert.equal((await read(dining, "/sales/" + first.id)).status, "submitted");
    const requested = await write(dining, print, {
      bills, expected_context: bill.expected_context, requested_template_name: "Counter receipt",
    }, 200);
    assert.deepEqual(requested.bills.map(row => row.status), ["bill_requested", "bill_requested"]);
    assert.equal(new Set(requested.bills.map(row => row.document_number)).size, 2);
    assert.equal(requested.bills[0].receipt.requested_template_name, "Counter receipt");
  } finally {
    sockets.forEach(socket => socket.terminate());
  }
});

test("Home banner is private to the user and preserves other JSON preferences", async () => {
  const f = await saleTypeFixture("personal-workspace-banner");
  const path = "/api/admin/workspace-home/banner";
  const peerId = "personal-workspace-banner-peer";
  await account(peerId, f.business, "editor");
  const peer = (await status(await request("/api/auth/login", null, "POST", {
    email: emailFor(peerId), passwordProof: proofFor(emailFor(peerId)), authVersion: version,
  }), 200)).token;
  await prepare("UPDATE users SET preferences_json=? WHERE id=?", JSON.stringify({ anotherPreference: true }), f.owner).run();
  const preferences = async () => JSON.parse(await prepare("SELECT preferences_json FROM users WHERE id=?", f.owner).first("preferences_json"));
  const jpeg = await readFile(resolve(root, "apps/control/src/assets/workspace-welcome.jpg"));
  const png = Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/FioAAAAASUVORK5CYII=", "base64");
  const upload = (body, contentType, token = f.token) => runtime.dispatchFetch("http://localhost" + path, {
    method: "PUT", headers: { authorization: "Bearer " + token, "content-type": contentType }, body,
  });

  assert.equal((await request(path, null)).status, 401);
  assert.equal((await request(path, f.token)).status, 204);
  await status(await upload(jpeg, "image/jpeg"), 200);
  const first = await preferences();
  assert.equal(first.anotherPreference, true);
  assert.match(first.mobileHomeBannerId, /^[0-9a-f-]+$/);
  const original = await request(path, f.token);
  assert.equal(original.headers.get("content-type"), "image/jpeg");
  assert.equal(original.headers.get("cache-control"), "private, no-store");
  assert.deepEqual(Buffer.from(await original.arrayBuffer()), jpeg);
  assert.equal((await request(path, peer)).status, 204);
  await status(await upload(png, "image/png", peer), 200);

  await status(await upload("not an image", "image/png"), 400);
  const oversized = await upload(Buffer.alloc(800 * 1024 + 1), "image/png");
  assert.equal(oversized.status, 413);
  assert.equal((await oversized.arrayBuffer()).byteLength, 0);
  assert.deepEqual(await preferences(), first);
  await status(await upload(png, "image/png"), 200);
  const second = await preferences();
  assert.notEqual(second.mobileHomeBannerId, first.mobileHomeBannerId);
  const replacement = await request(path, f.token);
  assert.equal(replacement.headers.get("content-type"), "image/png");
  assert.deepEqual(Buffer.from(await replacement.arrayBuffer()), png);
  const bucket = await runtime.getR2Bucket("SALE_ATTACHMENTS");
  const prefix = `workspace-banners/${f.owner}/`;
  assert.deepEqual((await bucket.list({ prefix })).objects.map(object => object.key), [prefix + second.mobileHomeBannerId]);

  await status(await request(path, f.token, "DELETE"), 200);
  assert.deepEqual(await preferences(), { anotherPreference: true });
  assert.equal((await request(path, f.token)).status, 204);
  assert.equal((await bucket.list({ prefix })).objects.length, 0);
  assert.deepEqual(Buffer.from(await (await request(path, peer)).arrayBuffer()), png);
});

test("Sale creation source stays fixed across backend payment takeover and filters lists before paging", async () => {
  const f = await saleTypeFixture('sale-created-source');
  const profile = await f.profile('Source register');
  const nativeToken = await start(profile, f.discovery);
  const native = await write(nativeToken, '/sales', { sale_type: 'take_away', lines: [f.line] });
  const base = setup + '/sales';
  const options = await status(await request(base + '/form-options', f.token), 200);
  const context = await status(await request(base + '/form-context?branch_id=' + f.branch, f.token), 200);
  const body = { branch_id: f.branch, profile_id: null, customer_id: options.customers.find(row => row.is_walk_in).id,
    sale_type: 'take_away', posting_date: context.business_date, apply_tax: false,
    lines: [{ ...f.line, line_key: 'source-item' }] };
  const backend = await status(await request(base, f.token, 'POST', body, randomUUID()), 201);
  const backendProfile = await status(await request(base, f.token, 'POST', { ...body, profile_id: profile.id }, randomUUID()), 201);
  assert.equal(backend.created_source, 'admin');
  assert.equal(backendProfile.created_source, 'admin');
  let original = await status(await request(base + '/' + native.id + '/form', f.token), 200);
  assert.equal(original.created_source, 'pos');
  const edit = { ...body, profile_id: profile.id, revision: original.revision,
    lines: [{ ...f.line, line_key: original.lines[0].line_key || 'native-item' }],
    payments: [{ id: randomUUID(), ...f.tender(50), payment_date: context.business_date }] };
  original = await status(await request(base + '/' + native.id + '/form', f.token, 'PATCH', edit, randomUUID()), 200);
  assert.equal(original.origin, 'admin', 'backend owns the payment workflow');
  assert.equal(original.created_source, 'pos', 'creation source remains POS');
  const detail = await status(await request(base + '/' + native.id, f.token), 200);
  assert.equal(detail.sale.created_source, 'pos');
  const pos = await status(await request(base + '?created_source=pos&page_size=1', f.token), 200);
  assert.equal(pos.total, 1);
  assert.deepEqual(pos.sales.map(row => row.id), [native.id]);
  const adminPage = await status(await request(base + '?created_source=admin&page_size=1', f.token), 200);
  assert.equal(adminPage.total, 2);
  assert.equal(adminPage.has_more, true);
  assert.equal(adminPage.sales[0].created_source, 'admin');
  const second = await status(await request(base + '?created_source=admin&page_size=1&page=2', f.token), 200);
  assert.notEqual(second.sales[0].id, adminPage.sales[0].id);
  assert.deepEqual(new Set([adminPage.sales[0].id, second.sales[0].id]), new Set([backend.id, backendProfile.id]));
  const paid = await status(await request(base + '?created_source=admin&status=paid', f.token), 200);
  assert.equal(paid.total, 0);
  await status(await request(base + '?created_source=unknown', f.token), 400);
  await status(await request(base, f.token, 'POST', { ...body, created_source: 'pos' }, randomUUID()), 400);
  await assert.rejects(prepare("UPDATE sales SET created_source='pos' WHERE id=?", backend.id).run(), /SALE_CREATED_SOURCE_IMMUTABLE/);
});

test("Legacy branch rule appears in context and applies a third-level tax after an explicit mode selection", async () => {
  const f = await saleTypeFixture('branch-third-level-tax');
  await prepare('UPDATE products SET price_cents=11 WHERE id=?', f.product).run();
  const rule = { ...compoundTax, id: 'legacy-vat', tax_name: '10% VAT', tax_mode: 'disabled',
    tax_1_rate: 0, tax_2_rate: 0, tax_3_rate: 10, calculate_tax_3_after_adding_tax_1: false,
    calculate_tax_3_after_adding_tax_2: false };
  await prepare('UPDATE branches SET tax_settings_json=? WHERE id=?', JSON.stringify({ tax_rules: [rule], default_tax_rule_id: rule.id }), f.branch).run();
  const base = setup + '/sales';
  let context = await status(await request(base + '/form-context?branch_id=' + f.branch, f.token), 200);
  assert.equal(context.taxes.tax_rules[0].id, rule.id);
  assert.equal(context.taxes.tax_rules[0].tax_mode, 'disabled');
  let revision = 0;
  for (const mode of ['exclusive', 'inclusive']) {
    await status(await request('/api/admin/branches/' + f.branch + '/tax-settings', f.token, 'PATCH', {
      revision: revision++, tax_rules: [{ ...rule, tax_mode: mode }], default_tax_rule_id: rule.id,
    }), 200);
    context = await status(await request(base + '/form-context?branch_id=' + f.branch, f.token), 200);
    assert.equal(context.taxes.tax_rules[0].tax_mode, mode);
    const quote = await status(await request(base + '/quote', f.token, 'POST', { branch_id: f.branch, profile_id: null,
      lines: [{ ...f.line, line_key: 'tax-level-three' }], apply_tax: true, tax_rule_id: rule.id }), 200);
    assert.equal(quote.totals.tax_minor, mode === 'exclusive' ? 110 : 100);
    assert.equal(quote.totals.total_minor, mode === 'exclusive' ? 1210 : 1100);
  }
});

test("Admin sale activity saves private attachments and dated comments as JSON without changing totals", async () => {
  const f = await saleTypeFixture('admin-sale-activity');
  const foreign = await saleTypeFixture('admin-sale-activity-foreign');
  const base = setup + '/sales';
  const options = await status(await request(base + '/form-options', f.token), 200);
  const context = await status(await request(base + '/form-context?branch_id=' + f.branch, f.token), 200);
  const upload = async (text, name, token = f.token, expected = 201) => {
    const data = new FormData();
    data.append('file', new Blob([text], { type: 'application/pdf' }), name);
    const serialized = new Request('http://localhost' + base + '/attachments', { method: 'POST', body: data });
    return status(await runtime.dispatchFetch(serialized.url, {
      method: 'POST', headers: { authorization: 'Bearer ' + token, 'content-type': serialized.headers.get('content-type') }, body: await serialized.arrayBuffer(),
    }), expected);
  };
  const attachment = await upload('%PDF-fixture', 'Invoice proof.pdf');
  assert.equal(attachment.name, 'Invoice proof.pdf');
  assert.equal(attachment.size, 12);
  assert.equal(attachment.content_type, 'application/pdf');
  assert.equal(attachment.added_by, f.owner);
  assert.equal(attachment.added_by_name, f.owner);
  assert.ok(!('url' in attachment));
  const download = await request(base + '/attachments/' + attachment.id, f.token);
  assert.equal(download.status, 200);
  assert.equal(await download.text(), '%PDF-fixture');
  assert.match(download.headers.get('content-disposition'), /^attachment;/);
  assert.equal(download.headers.get('cache-control'), 'private, no-store');
  await status(await request(base + '/attachments/' + attachment.id, foreign.token), 404);
  await status(await request(base + '/attachments/' + attachment.id, null), 401);
  await upload('', 'empty.pdf', f.token, 400);
  await status(await request(base + '/attachments', f.token, 'POST', { file: 'invalid' }), 400);
  const manager = 'sale-activity-manager';
  await account(manager, f.business, 'manager');
  const managerToken = (await status(await request('/api/auth/login', null, 'POST', {
    email: emailFor(manager), passwordProof: proofFor(emailFor(manager)), authVersion: version,
  }), 200)).token;
  await status(await request(base + '/attachments/' + attachment.id, managerToken), 404);
  const body = { branch_id: f.branch, customer_id: options.customers.find(row => row.is_walk_in).id,
    sale_type: 'take_away', posting_date: context.business_date, apply_tax: false,
    lines: [{ ...f.line, line_key: 'activity-line' }],
    activity: { attachment_ids: [attachment.id], comments: [{ id: 'comment-one', text: '  Receipt checked  ' }] } };
  const quote = await status(await request(base + '/quote', f.token, 'POST', body), 200);
  const key = randomUUID();
  let sale = await status(await request(base, f.token, 'POST', body, key), 201);
  assert.equal(sale.total_minor, quote.totals.total_minor);
  assert.equal(sale.activity.attachments[0].id, attachment.id);
  const comment = sale.activity.comments[0];
  assert.equal(comment.text, 'Receipt checked');
  assert.equal(comment.created_by, f.owner);
  assert.equal(comment.created_by_name, f.owner);
  assert.ok(Number.isFinite(Date.parse(comment.created_at)));
  const stored = JSON.parse(await prepare('SELECT activity_json FROM sales WHERE id=?', sale.id).first('activity_json'));
  assert.deepEqual(stored, sale.activity);
  const replay = await status(await request(base, f.token, 'POST', body, key), 201);
  assert.equal(replay.id, sale.id);
  assert.equal(replay.activity.comments.length, 1);
  const edit = base + '/' + sale.id + '/form';
  assert.deepEqual((await status(await request(edit, f.token), 200)).activity, sale.activity);
  assert.deepEqual((await status(await request(base + '/' + sale.id, f.token), 200)).sale.activity, sale.activity);
  assert.equal((await request(base + '/attachments/' + attachment.id, managerToken)).status, 200);
  const revision = sale.revision;
  const change = { ...body, revision, activity: { attachment_ids: [], comments: [
    { id: comment.id, text: comment.text }, { id: 'comment-two', text: 'Follow up tomorrow' },
  ] } };
  sale = await status(await request(edit, managerToken, 'PATCH', change, randomUUID()), 200);
  assert.equal(sale.total_minor, quote.totals.total_minor);
  assert.deepEqual(sale.activity.attachments, []);
  assert.equal(sale.activity.comments.length, 2);
  assert.deepEqual(sale.activity.comments[0], comment);
  assert.equal(sale.activity.comments[1].created_by, manager);
  await status(await request(edit, f.token, 'PATCH', { ...change, activity: { attachment_ids: [], comments: [{ id: 'stale', text: 'stale' }] } }, randomUUID()), 409);
  const { activity, ...legacy } = body;
  sale = await status(await request(edit, f.token, 'PATCH', { ...legacy, revision: sale.revision }, randomUUID()), 200);
  assert.equal(sale.activity.comments.length, 2, 'older clients preserve activity');
  const invalidActivity = async activity => status(await request(edit, f.token, 'PATCH', { ...legacy, revision: sale.revision, activity }, randomUUID()), 400);
  await invalidActivity({ attachment_ids: [], comments: [{ id: comment.id, text: 'Changed history' }] });
  await invalidActivity({ attachment_ids: [], comments: [{ id: 'spoof', text: 'Spoof', created_by: foreign.owner }] });
  await invalidActivity({ attachment_ids: [], comments: [{ id: 'long', text: 'x'.repeat(2001) }] });
  await invalidActivity({ attachment_ids: Array.from({ length: 21 }, (_, i) => 'attachment_' + i), comments: [] });
  const foreignFile = await upload('foreign', 'foreign.pdf', foreign.token);
  await status(await request(edit, f.token, 'PATCH', { ...legacy, revision: sale.revision,
    activity: { attachment_ids: [foreignFile.id], comments: [] } }, randomUUID()), 404);
  const share = await adminWrite('/sales/' + sale.id + '/invoice-shares', 'POST', { format: 'a4' }, 201, f.token);
  const publicInvoice = await status(await request('/api/public/invoices/' + share.token, null), 200);
  assert.equal(publicInvoice.detail.sale.activity, undefined, 'internal comments stay off shared invoices');
  assert.equal((await status(await request(edit, f.token), 200)).activity.comments.length, 2);
});

test("Admin sale form creates and edits pending invoices with scoped catalog, quotes and revision guards", async () => {
  const f = await saleTypeFixture("admin-sale-form");
  const profile = await f.profile("Admin invoice", { tax_rules: [compoundTax], default_tax_rule_id: compoundTax.id });
  const base = setup + "/sales";
  const scoped = "?profile_id=" + profile.id;
  const preflight = await request(base + scoped, null, "OPTIONS", undefined, undefined, {
    origin: "https://admin.test", "access-control-request-method": "POST",
    "access-control-request-headers": "content-type,authorization,idempotency-key",
  });
  assert.equal(preflight.status, 204);
  assert.match(preflight.headers.get("access-control-allow-headers"), /idempotency-key/i);
  const options = await status(await request(base + "/form-options", f.token), 200);
  assert.ok(options.profiles.some(row => row.id === profile.id));
  const customer = options.customers.find(row => row.is_walk_in);
  assert.ok(customer);
  const context = await status(await request(base + "/form-context" + scoped, f.token), 200);
  assert.equal(context.unavailable, "");
  assert.equal(context.currency, "USD");
  assert.equal(context.sale_types.length, 4);
  const catalog = await status(await request(base + "/products" + scoped + "&query=Coffee", f.token), 200);
  assert.deepEqual(catalog.products.map(row => row.id), [f.product]);
  assert.deepEqual((await status(await request(base + "/products" + scoped + "&query=missing", f.token), 200)).products, []);
  assert.equal((await status(await request(base + "/products" + scoped + "&product_id=" + f.product, f.token), 200)).products[0].id, f.product);
  const body = { customer_id: customer.id, sale_type: "take_away", table_id: null, guest_cover: null,
    posting_date: context.business_date, tax_rule_id: compoundTax.id, note: "Admin invoice",
    lines: [{ ...f.line, line_key: "admin-item", quantity: 2.5, discount_minor: 50, discount_note: "Offer" }] };
  const quote = await status(await request(base + "/quote" + scoped, f.token, "POST", body), 200);
  const key = randomUUID();
  const save = { ...body, expected_total_minor: quote.totals.total_minor };
  const sale = await status(await request(base + scoped, f.token, "POST", save, key), 201);
  assert.equal(sale.total_minor, quote.totals.total_minor);
  assert.equal(sale.status, "open");
  assert.equal(sale.created_by_name, f.owner);
  assert.equal((await status(await request(base + scoped, f.token, "POST", save, key), 201)).id, sale.id);
  const editPath = base + "/" + sale.id + "/form";
  const loaded = await status(await request(editPath, f.token), 200);
  assert.equal(loaded.lines[0].quantity, 2.5);
  const changes = { ...body, revision: sale.revision, note: "Changed", lines: [{ ...body.lines[0], quantity: 3 }] };
  const updatedQuote = await status(await request(base + "/quote" + scoped, f.token, "POST", { ...changes, sale_id: sale.id }), 200);
  const updated = await status(await request(editPath, f.token, "PATCH", { ...changes, expected_total_minor: updatedQuote.totals.total_minor }, randomUUID()), 200);
  assert.equal(updated.revision, sale.revision + 1);
  assert.equal(updated.lines[0].line_key, "admin-item");
  assert.equal(updated.note, "Changed");
  await status(await request(editPath, f.token, "PATCH", changes, randomUUID()), 409);
  await status(await request(base + scoped, f.token, "POST", { ...save, move_table: true }, randomUUID()), 400);
  await status(await request(base + "/form-options", null), 401);
  await status(await request(base + "/form-context" + scoped, admin), 404);
  await status(await request(editPath, admin), 404);
  const editor = "admin-form-editor";
  await account(editor, f.business, "editor");
  const editorToken = (await status(await request("/api/auth/login", null, "POST", {
    email: emailFor(editor), passwordProof: proofFor(emailFor(editor)), authVersion: version,
  }), 200)).token;
  await status(await request(base + "/form-options", editorToken), 403);
  const native = await start(profile, f.discovery);
  await write(native, "/sales/" + updated.id + "/checkout", {
    revision: updated.revision, expected_total_minor: updated.total_minor, payments: [f.tender(updated.total_minor)],
  }, 404);
  const required = await f.profile("Shift required", { working_day_enabled: true, cashier_shift_enabled: true });
  const requiredContext = await status(await request(base + "/form-context?profile_id=" + required.id, f.token), 200);
  assert.equal(requiredContext.unavailable, "");
  const independent = await status(await request(base + "?profile_id=" + required.id, f.token, "POST", { ...body, tax_rule_id: undefined }, randomUUID()), 201);
  assert.equal(independent.working_day_id, null);
  assert.equal(independent.shift_id, null);
});

test("Branch settings list scoped information and save validated tax rules with access and revision guards", async () => {
  const f = await saleTypeFixture("branch-tax-settings");
  const other = await saleTypeFixture("branch-tax-foreign");
  const base = "/api/admin/branches", path = base + "/" + f.branch;
  const get = async () => status(await request(path, f.token), 200);
  const empty = await get();
  assert.equal(empty.branch.name, "Sale types");
  assert.equal(empty.branch.id, f.branch);
  assert.deepEqual(empty.tax_settings, { tax_rules: [], default_tax_rule_id: null, revision: 0 });
  const rules = [{ ...compoundTax, id: "branch-vat", tax_name: "Branch VAT" }];
  const body = { revision: 0, tax_rules: rules, default_tax_rule_id: rules[0].id };
  const patch = (fields, expected = 200) => request(path + "/tax-settings", f.token, "PATCH", fields).then(response => status(response, expected));
  const saved = await patch(body);
  assert.deepEqual(saved.tax_settings, { ...body, revision: 1 });
  assert.deepEqual((await get()).tax_settings, saved.tax_settings);
  await patch(body, 409);
  for (const change of [
    { tax_rules: [{ ...rules[0], tax_1_rate: -1 }] },
    { tax_rules: [{ ...rules[0], tax_mode: "disabled" }] },
    { tax_rules: [rules[0], rules[0]] },
    { default_tax_rule_id: "foreign-default" },
    { tax_rules: {} },
  ]) await patch({ ...body, revision: 1, ...change }, 400);
  assert.equal((await get()).tax_settings.revision, 1);
  await status(await request(path, f.token, "PATCH", { revision: 1,
    information: { name: "Must not save", phone: "", address: "" }, information_revision: empty.information_revision,
    tax_rules: [{ ...rules[0], tax_mode: "disabled" }], default_tax_rule_id: rules[0].id }), 400);
  assert.equal((await get()).branch.name, empty.branch.name);
  await status(await request(path, null), 401);
  await status(await request(path, other.token), 404);
  await status(await request(path + "/tax-settings", other.token, "PATCH", body), 404);
  await account("branch-tax-editor", f.business, "editor");
  const editor = (await status(await request("/api/auth/login", null, "POST", {
    email: emailFor("branch-tax-editor"), passwordProof: proofFor(emailFor("branch-tax-editor")), authVersion: version,
  }), 200)).token;
  await status(await request(base, editor), 200);
  await status(await request(path, editor), 403);
  await status(await request(path + "/tax-settings", editor, "PATCH", { ...body, revision: 1 }), 403);
  const access = await status(await request("/api/admin/workspace-access", f.token), 200);
  assert.ok(access.accessibleControlPages.includes("branches"));
  assert.ok(!(await status(await request("/api/admin/workspace-access", editor), 200)).accessibleControlPages.includes("branches"));
  await prepare("UPDATE businesses SET disabled_control_modules_json='[\"business\"]' WHERE id=?", f.business).run();
  await status(await request(path, f.token), 403);
  await status(await request(path + "/tax-settings", f.token, "PATCH", { ...body, revision: 1 }), 403);
  assert.ok(!(await status(await request("/api/admin/workspace-access", f.token), 200)).accessibleControlPages.includes("branches"));
});

test("Branch information edits save with taxes, reject stale changes and keep default business contact details synchronized", async () => {
  const f = await saleTypeFixture("branch-info-edits");
  const path = "/api/admin/branches/" + f.branch;
  const get = route => request(route || path, f.token).then(response => status(response, 200));
  const patch = (route, body, expected = 200, who = f.token) => request(route, who, "PATCH", body).then(response => status(response, expected));
  const initial = await get();
  const information = { name: "  Riverside bakery  ", phone: " 012 345 678 ", address: " Street 1\nPhnom Penh " };
  const saved = await patch(path, { revision: 0, information_revision: initial.information_revision, information,
    tax_rules: [compoundTax], default_tax_rule_id: compoundTax.id });
  assert.equal(saved.branch.name, "Riverside bakery");
  assert.equal(saved.branch.phone, "012 345 678");
  assert.equal(saved.branch.address, "Street 1\nPhnom Penh");
  assert.equal(saved.tax_settings.revision, 1);
  assert.deepEqual(saved.tax_settings.tax_rules, [compoundTax]);
  assert.notEqual(saved.information_revision, initial.information_revision);
  assert.equal((await get("/api/admin/branches")).branches.find(branch => branch.id === f.branch).name, "Riverside bakery");
  assert.equal((await prepare("SELECT phone FROM businesses WHERE id=?", f.business).first()).phone, "");
  for (const invalid of [{ ...information, name: " " }, { ...information, phone: 123 }, { ...information, address: "x".repeat(501) }])
    await patch(path, { revision: 1, information_revision: saved.information_revision, information: invalid, tax_rules: [], default_tax_rule_id: null }, 400);
  assert.deepEqual((await get()).tax_settings.tax_rules, [compoundTax], "invalid information must not save tax edits");
  await patch(path, { revision: 0, information_revision: initial.information_revision, information }, 409);
  await prepare("UPDATE branches SET name='Changed by another editor' WHERE id=?", f.branch).run();
  await patch(path, { revision: 1, information_revision: saved.information_revision, information, tax_rules: [], default_tax_rule_id: null }, 409);
  assert.deepEqual((await get()).tax_settings.tax_rules, [compoundTax]);
  await patch(path, { revision: 1, information }, 404, admin);

  const defaultId = await prepare("SELECT id FROM branches WHERE business_id=? AND is_default=1", f.business).first("id");
  const defaultPath = "/api/admin/branches/" + defaultId;
  const contacts = [{ label: "Main", number: "old phone" }, { label: "Delivery", number: "second phone" }];
  const locations = [{ label: "Main", address: "Old address", mapUrl: "https://maps.example.test/main", showInMenu: true }, { label: "Warehouse", address: "Second address" }];
  await prepare("UPDATE businesses SET phone='old phone',address='Old address',contact_numbers_json=?,locations_json=? WHERE id=?", JSON.stringify(contacts), JSON.stringify(locations), f.business).run();
  const before = await get(defaultPath);
  const primary = await patch(defaultPath, { revision: 0, information_revision: before.information_revision,
    information: { name: "Main branch", phone: "new phone", address: "New address" } });
  assert.equal(primary.branch.phone, "new phone");
  assert.equal(primary.branch.address, "New address");
  const business = await prepare("SELECT name,phone,address,contact_numbers_json,locations_json FROM businesses WHERE id=?", f.business).first();
  assert.equal(business.name, f.business, "branch name is independent of the business name");
  assert.equal(business.phone, "new phone");
  assert.equal(business.address, "New address");
  assert.deepEqual(JSON.parse(business.contact_numbers_json), [{ ...contacts[0], number: "new phone" }, contacts[1]]);
  assert.deepEqual(JSON.parse(business.locations_json), [{ ...locations[0], address: "New address" }, locations[1]]);
  const cleared = await patch(defaultPath, { revision: 1, information_revision: primary.information_revision,
    information: { name: "Main branch", phone: "", address: "" } });
  assert.equal(cleared.branch.phone, "");
  assert.equal(cleared.branch.address, "");
});

test("Product searches support full Khmer names and literal wildcard characters without LIKE pattern errors", async () => {
  const f = await saleTypeFixture("khmer-product-search");
  const name = "ឆាខាត់ណាផ្សិតខ្មៅ";
  await prepare("UPDATE products SET name_km=?,code='101_%',name_en='STIR-FRIED BABY BROCCOLI' WHERE id=?", name, f.product).run();
  const base = setup + "/sales/products?branch_id=" + f.branch + "&query=";
  for (const query of [name, "ខាត់ណា", "stir-fried baby", "101_%"])
    assert.deepEqual((await status(await request(base + encodeURIComponent(query), f.token), 200)).products.map(row => row.id), [f.product]);
  assert.deepEqual((await status(await request(base + encodeURIComponent("%no-match"), f.token), 200)).products, []);
  assert.equal((await status(await request(base + "&product_id=" + f.product, f.token), 200)).products[0].id, f.product);
});

test("Admin sales without a POS profile use branch tax rules for quotes, discounts, balances and saved bills", async () => {
  const f = await saleTypeFixture("admin-branch-taxes");
  await prepare("UPDATE products SET price_cents=10 WHERE id=?", f.product).run();
  const vat = { ...compoundTax, id: "branch-vat-10", tax_name: "Branch VAT 10%", tax_2_rate: 0, tax_3_rate: 0 };
  const inclusive = { ...vat, id: "branch-included", tax_mode: "inclusive", tax_name: "Included VAT" };
  const taxPath = "/api/admin/branches/" + f.branch + "/tax-settings";
  await status(await request(taxPath, f.token, "PATCH", { revision: 0, tax_rules: [vat, inclusive], default_tax_rule_id: vat.id }), 200);
  const base = setup + "/sales", scope = "?branch_id=" + f.branch;
  const context = await status(await request(base + "/form-context" + scope, f.token), 200);
  assert.deepEqual(context.taxes.tax_rules, [vat, inclusive]);
  assert.equal(context.taxes.default_tax_rule_id, vat.id);
  const body = { branch_id: f.branch, profile_id: null, sale_type: "take_away", posting_date: context.business_date,
    lines: [{ ...f.line, line_key: "branch-tax-item", quantity: 2, discount_minor: 200 }],
    payments: [{ id: randomUUID(), ...f.tender(100), payment_date: context.business_date }] };
  const quote = fields => request(base + "/quote" + scope, f.token, "POST", fields).then(response => status(response, 200));
  const quoted = await quote(body);
  assert.equal(quoted.totals.subtotal_minor, 2000);
  assert.equal(quoted.totals.discount_minor, 200);
  assert.equal(quoted.totals.tax_minor, 180);
  assert.equal(quoted.totals.total_minor, 1980);
  assert.equal(quoted.balance_minor, 1880);
  const sale = await status(await request(base + scope, f.token, "POST", { ...body, expected_total_minor: 1980 }, randomUUID()), 201);
  assert.equal(sale.profile_id, null);
  assert.equal(sale.tax_mode, "exclusive");
  assert.equal(sale.tax_minor, 180);
  assert.equal(sale.receipt.tax_rule_id, vat.id);
  assert.equal(sale.balance_minor, 1880);
  assert.equal((await quote({ ...body, apply_tax: false })).totals.tax_minor, 0);
  const inclusiveBody = { ...body, apply_tax: true, tax_rule_id: inclusive.id, tax_mode: "exclusive", payments: [] };
  const included = await quote(inclusiveBody);
  assert.equal(included.totals.tax_minor, 162);
  assert.equal(included.totals.total_minor, 1780);
  await status(await request(base + scope, f.token, "POST", { ...inclusiveBody, expected_total_minor: 1780 }, randomUUID()), 400);
  const { tax_mode: ignoredMode, ...includedSave } = inclusiveBody;
  const includedSale = await status(await request(base + scope, f.token, "POST", { ...includedSave, expected_total_minor: 1780 }, randomUUID()), 201);
  assert.equal(includedSale.tax_mode, "inclusive", "the selected branch rule owns the tax mode");
  assert.equal(includedSale.tax_minor, 162);
  assert.equal(includedSale.total_minor, 1780);
  assert.equal(JSON.parse(includedSale.tax_rule_json).tax_mode, "inclusive");
  const profile = await f.profile("No tax register");
  const profileContext = await status(await request(base + "/form-context" + scope + "&profile_id=" + profile.id, f.token), 200);
  assert.deepEqual(profileContext.taxes.tax_rules, []);
  assert.equal((await status(await request(base + "/quote" + scope + "&profile_id=" + profile.id, f.token, "POST", { ...body, profile_id: profile.id }), 200)).totals.tax_minor, 0);
  await status(await request(base + "/quote" + scope, f.token, "POST", { ...body, tax_rule_id: "another-branch-rule" }), 400);
  await status(await request(taxPath, f.token, "PATCH", { revision: 1, tax_rules: [{ ...vat, tax_1_rate: 20 }], default_tax_rule_id: vat.id }), 200);
  const reopened = await status(await request(base + "/" + sale.id + "/form", f.token), 200);
  assert.equal(reopened.tax_minor, 180);
  assert.equal(JSON.parse(reopened.tax_rule_json).tax_1_rate, 10);
});

test("Admin sale form supports branch-only invoices, dated partial payments and full settlement", async () => {
  const f = await saleTypeFixture("admin-branch-payments");
  const base = setup + "/sales";
  const options = await status(await request(base + "/form-options", f.token), 200);
  assert.equal(options.profiles.length, 0);
  const branch = options.branches.find(row => row.id === f.branch);
  assert.ok(branch);
  const customer = options.customers.find(row => row.is_walk_in);
  const scope = "?branch_id=" + branch.id;
  const context = await status(await request(base + "/form-context" + scope, f.token), 200);
  assert.equal(context.unavailable, "");
  assert.equal(context.tables.length, 0);
  assert.ok((await status(await request(base + "/products" + scope, f.token), 200)).products.some(product => product.id === f.product));
  const body = { branch_id: branch.id, profile_id: null, working_day_id: null, shift_id: null,
    customer_id: customer.id, sale_type: "take_away", posting_date: "2026-12-01",
    lines: [{ ...f.line, line_key: "branch-item", quantity: 2, unit: "cup" }],
    payments: [{ id: randomUUID(), ...f.tender(100), payment_date: "2026-11-30", reference: "Deposit" }] };
  const key = randomUUID();
  const partial = await status(await request(base + scope, f.token, "POST", body, key), 201);
  assert.equal(partial.branch_id, branch.id);
  assert.equal(partial.profile_id, null);
  assert.equal(partial.working_day_id, null);
  assert.equal(partial.shift_id, null);
  assert.equal(partial.payment_status, "partially_paid");
  assert.equal(partial.paid_minor, 100);
  assert.equal(partial.balance_minor, 300);
  assert.equal(partial.lines[0].unit, "cup");
  assert.equal(partial.payments[0].payment_date, "2026-11-30");
  assert.match(partial.document_number, /^ADM-/);
  const activityPath = `/api/admin/workspace-home?branchId=${branch.id}&includeActivity=1`;
  const beforeSettlement = await status(await request(activityPath, f.token), 200);
  assert.equal(beforeSettlement.counts.pendingSales, 1);
  assert.deepEqual(beforeSettlement.activity.pendingSales.map(row => row.id), [partial.id]);
  await status(await request(base + scope, f.token, "POST", body, key), 201);
  assert.equal((await status(await request(base + "/" + partial.id + "/form", f.token), 200)).payments.length, 1);
  const closedDay = "admin-payment-prior-day";
  await prepare("INSERT INTO working_days(id,business_id,branch_id,business_date,timezone,opened_at,opened_by,closed_at,closed_by) VALUES(?,?,?,'2026-12-01','Asia/Phnom_Penh','2026-12-01T00:00:00Z',?,'2026-12-01T12:00:00Z',?)", closedDay, f.business, branch.id, f.owner, f.owner).run();
  await prepare("UPDATE sales SET working_day_id=? WHERE id=?", closedDay, partial.id).run();
  const more = { ...body, working_day_id: closedDay, revision: partial.revision, payments: [
    { id: randomUUID(), ...f.tender(100), payment_date: "2026-12-01" },
    { id: randomUUID(), ...f.tender(200), payment_date: "2026-12-02", reference: "Balance" },
  ] };
  const paid = await status(await request(base + "/" + partial.id + "/form", f.token, "PATCH", more, randomUUID()), 200);
  assert.equal(paid.payment_status, "paid");
  assert.equal(paid.status, "paid");
  assert.equal(paid.balance_minor, 0);
  assert.equal(paid.payments.length, 3);
  assert.deepEqual(paid.payments.map(payment => payment.payment_date), ["2026-11-30", "2026-12-01", "2026-12-02"]);
  const afterSettlement = await status(await request(activityPath, f.token), 200);
  assert.equal(afterSettlement.counts.pendingSales, 0);
  assert.deepEqual(afterSettlement.activity.pendingSales, []);
  const list = await status(await request(base + "?branch_id=" + branch.id, f.token), 200);
  assert.ok(list.sales.some(row => row.id === partial.id && row.payment_status === "paid"));
  const detail = await status(await request(base + "/" + partial.id, f.token), 200);
  assert.equal(detail.payments[2].payment_date, "2026-12-02");
  await status(await request(base + "/" + partial.id + "/form", f.token, "PATCH", { ...more, revision: paid.revision,
    payments: [{ id: randomUUID(), ...f.tender(1), payment_date: "2026-12-03" }] }, randomUUID()), 400);
  await status(await request(base + scope, f.token, "POST", { ...body, payments: [{ ...body.payments[0], payment_date: "2026-02-30" }] }, randomUUID()), 400);
  const noBranch = { ...body, branch_id: undefined, payments: [] };
  const auto = await status(await request(base, f.token, "POST", noBranch, randomUUID()), 201);
  assert.equal(auto.branch_id, (options.branches.find(row => row.is_default) || options.branches[0]).id);
  const removableBody = { ...body, payments: [], lines: [{ ...f.line, line_key: "remove-first" }, { ...f.line, line_key: "keep-second" }] };
  const removable = await status(await request(base, f.token, "POST", removableBody, randomUUID()), 201);
  const removed = await status(await request(base + "/" + removable.id + "/form", f.token, "PATCH", { ...removableBody,
    revision: removable.revision, lines: [removableBody.lines[1]] }, randomUUID()), 200);
  assert.equal(removed.lines.length, 1);
  assert.equal(removed.lines[0].line_key, "keep-second");
  const removedDetail = await status(await request(base + "/" + removable.id, f.token), 200);
  assert.equal(removedDetail.voided_lines[0].line_key, "remove-first");
  assert.deepEqual((await prepare("PRAGMA foreign_key_check").all()).results, []);
});

test("Control cancels unpaid pending sales with permission and preserves their history", async () => {
  const f = await saleTypeFixture("admin-sale-cancellation");
  const base = setup + "/sales";
  const options = await status(await request(base + "/form-options", f.token), 200);
  const context = await status(await request(base + "/form-context?branch_id=" + f.branch, f.token), 200);
  const body = {
    branch_id: f.branch, customer_id: options.customers.find(row => row.is_walk_in).id,
    sale_type: "take_away", posting_date: context.business_date, apply_tax: false,
    lines: [{ ...f.line, line_key: "cancel-item" }],
  };
  const create = (payments = []) => request(base, f.token, "POST", { ...body, payments }, randomUUID()).then(response => status(response, 201));
  const sale = await create();
  const payment = amount => ({ id: randomUUID(), ...f.tender(amount), payment_date: context.business_date });
  const partial = await create([payment(50)]);
  const paid = await create([payment(200)]);
  const profile = await f.profile("Register");
  const native = await write(await start(profile, f.discovery), "/sales", { sale_type: "take_away", lines: [f.line] });
  const detail = (id, token = f.token) => request(base + "/" + id, token).then(response => status(response, 200));
  const cancel = (row, { token = f.token, revision = row.revision, key = randomUUID() } = {}) =>
    request(base + "/" + row.id + "/cancel", token, "POST", { revision, reason: "Created by mistake" }, key);
  assert.equal((await detail(sale.id)).can_cancel, true);
  for (const ineligible of [partial, paid, native]) {
    assert.equal((await detail(ineligible.id)).can_cancel, false);
    assert.equal((await status(await cancel(ineligible), 409)).code, "SALE_NOT_CANCELLABLE");
  }
  assert.equal((await status(await cancel(sale, { revision: sale.revision + 1 }), 409)).code, "BILL_CHANGED");

  const manager = "admin-sale-cancellation-manager";
  await account(manager, f.business, "manager");
  const managerToken = (await status(await request("/api/auth/login", null, "POST", {
    email: emailFor(manager), passwordProof: proofFor(emailFor(manager)), authVersion: version,
  }), 200)).token;
  assert.equal((await detail(sale.id, managerToken)).can_cancel, false);
  assert.equal((await status(await cancel(sale, { token: managerToken }), 403)).code, "PERMISSION_DENIED");
  await prepare("UPDATE users SET permissions=? WHERE id=?", JSON.stringify({ allow_void_bill: true }), manager).run();
  assert.equal((await detail(sale.id, managerToken)).can_cancel, true);

  const activityPath = `/api/admin/workspace-home?branchId=${f.branch}&includeActivity=1`;
  const before = await status(await request(activityPath, f.token), 200);
  const key = randomUUID();
  const result = await status(await cancel(sale, { key, token: managerToken }), 200);
  assert.deepEqual(result, { id: sale.id, status: "cancelled" });
  assert.deepEqual(await status(await cancel(sale, { key, token: managerToken }), 200), result);
  const saved = await detail(sale.id);
  assert.equal(saved.can_cancel, false);
  assert.equal(saved.sale.status, "cancelled");
  assert.equal(saved.sale.revision, sale.revision + 1);
  assert.equal(saved.sale.reason, "Created by mistake");
  assert.equal(saved.lines[0].status, "cancelled");
  const after = await status(await request(activityPath, f.token), 200);
  assert.equal(after.counts.pendingSales, before.counts.pendingSales - 1);
  assert.ok(!after.activity.pendingSales.some(row => row.id === sale.id));
  const history = await status(await request(base + "?status=cancelled", f.token), 200);
  assert.ok(history.sales.some(row => row.id === sale.id));
});

test("new custom sale types can submit and pay without a table while profile restrictions remain enforced",async()=>{
  const f=await saleTypeFixture('sale-types-custom-counter');
  const profile=await f.profile('Custom counter',{table_mode:'required',allowed_sale_types:null});
  const restricted=await f.profile('Restricted counter',{table_mode:'required',allowed_sale_types:['pickup']});
  const optional=await f.profile('Optional tables',{table_mode:'optional'});
  const token=await start(profile,f.discovery);
  const optionalToken=await start(optional,f.discovery);
  const current=await f.manage();
  await f.manage('PUT',{revision:current.revision,sale_types:[...current.sale_types,
    {code:'drive_through',name:'Drive Through',enabled:true},
    {code:'table_service',name:'Table Service',enabled:true,require_table:true},
    {code:'catering',name:'Catering',enabled:false},
  ]});
  assert.ok((await read(token,'/context')).allowed_sale_types.some(type=>type.code==='drive_through'));
  assert.equal((await write(token,'/sales',{sale_type:'dine_in',table_id:null,lines:[f.line]})).table_id,null);
  await write(optionalToken,'/sales',{sale_type:'table_service',table_id:null,lines:[f.line]},400);
  for(const sale_type of ['table_service','catering','unknown_type'])
    await write(token,'/sales',{sale_type,table_id:null,lines:[f.line]},400);
  const restrictedToken=await start(restricted,f.discovery);
  await write(restrictedToken,'/sales',{sale_type:'drive_through',table_id:null,lines:[f.line]},400);
  const bill=await write(token,'/sales',{sale_type:'drive_through',table_id:null,lines:[f.line]});
  const submitted=await write(token,'/sales/'+bill.id+'/submit',{revision:bill.revision},200);
  const payment={
    revision:submitted.revision,expected_total_minor:submitted.total_minor,payments:[f.tender(submitted.total_minor)],
  };
  await write(token,'/sales/'+bill.id+'/checkout',{...payment,sale_type:'table_service'},400);
  const paid=await write(token,'/sales/'+bill.id+'/checkout',payment,200);
  assert.equal(paid.sale_type,'drive_through');
  assert.equal(paid.table_id,null);
});

test("business JSON sale types are shared across profiles and retain stable codes and unrelated settings",async()=>{
  const f=await saleTypeFixture("sale-types-shared");
  await prepare("UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.future_setting',42) WHERE id=?",f.business).run();
  const initial=await f.manage();
  assert.deepEqual(initial.sale_types.map(type=>[type.code,type.name]),[
    ["dine_in","Dine In"],["take_away","Take Away"],["delivery","Delivery"],["pickup","Pickup"],
  ]);
  const a=await f.profile("Front",{default_sale_type:"delivery"});
  const b=await f.profile("Counter",{default_sale_type:"take_away"});
  const tokenA=await start(a,f.discovery),tokenB=await start(b,f.discovery);
  assert.equal((await read(tokenA,"/context")).profile.config.default_sale_type,"delivery");
  const types=[...initial.sale_types.map(type=>({...type,name:type.code==="pickup"?"Collect at counter":type.name})),
    {code:"drive_through",name:"Drive Through",enabled:true}].reverse();
  const saved=await f.manage("PUT",{revision:initial.revision,sale_types:types});
  assert.equal((await f.options()).sale_types[0].code,"drive_through");
  for(const token of [tokenA,tokenB])assert.deepEqual((await read(token,"/context")).business.sale_types,saved.sale_types);
  assert.ok(!Object.hasOwn((await read(tokenA,"/context")).profile.config,"sale_types"));
  assert.equal(JSON.parse(await prepare("SELECT selling_settings_json FROM businesses WHERE id=?",f.business)
    .first("selling_settings_json")).future_setting,42);
  const changed=await f.patch(b,{default_sale_type:"drive_through"});
  assert.equal(changed.config.default_sale_type,"drive_through");
  assert.equal(a.config.default_sale_type,"delivery");
  await f.manage("PUT",{revision:initial.revision,sale_types:types},409);
});

test("sale type table-selection setting persists, defaults safely and is exposed in profile context",async()=>{
  const f=await saleTypeFixture("sale-types-require-table");
  const initial=await f.manage();
  assert.ok(initial.sale_types.every(type=>type.require_table===false));
  const saved=await f.manage("PUT",{revision:initial.revision,sale_types:initial.sale_types.map(type=>({
    ...type,require_table:type.code==="dine_in",
  }))});
  assert.equal(saved.sale_types.find(type=>type.code==="dine_in").require_table,true);
  assert.equal((await f.manage()).sale_types.find(type=>type.code==="dine_in").require_table,true);
  const json=JSON.parse(await prepare("SELECT selling_settings_json FROM businesses WHERE id=?",f.business).first("selling_settings_json"));
  assert.equal(json.sale_types.find(type=>type.code==="dine_in").require_table,true);
  assert.equal((await f.options()).sale_types.find(type=>type.code==="dine_in").require_table,true);
  const profile=await f.profile("Table setting context"),token=await start(profile,f.discovery);
  const context=await read(token,"/context");
  assert.equal(context.business.sale_types.find(type=>type.code==="dine_in").require_table,true);
  assert.equal(context.allowed_sale_types.find(type=>type.code==="dine_in").require_table,true);
  assert.ok((await status(await request(setup+"/sale-types",admin),200)).sale_types.every(type=>!type.require_table));
  for(const value of [null,1,"true",{},[]]) {
    await f.manage("PUT",{revision:saved.revision,sale_types:saved.sale_types.map(type=>({
      ...type,require_table:value,
    }))},400);
  }
  const olderClient=saved.sale_types.map(({require_table,...type})=>type);
  const preserved=await f.manage("PUT",{revision:saved.revision,sale_types:[...olderClient,
    {code:"counter_sale",name:"Counter Sale",enabled:true},
  ]});
  assert.equal(preserved.sale_types.find(type=>type.code==="dine_in").require_table,true);
  assert.equal(preserved.sale_types.find(type=>type.code==="counter_sale").require_table,false);
  const cleared=await f.manage("PUT",{revision:preserved.revision,sale_types:preserved.sale_types.map(type=>({
    ...type,require_table:false,
  }))});
  assert.ok(cleared.sale_types.every(type=>type.require_table===false));
  await f.manage("PUT",{revision:initial.revision,sale_types:initial.sale_types},409);
});

test("sale type management validates input, tenant boundaries, access and profile defaults",async()=>{
  const f=await saleTypeFixture("sale-types-validation");
  const initial=await f.manage();
  const put=(types,expected=400,extra={})=>f.manage("PUT",{revision:initial.revision,sale_types:types,...extra},expected);
  for(const types of [[],null,"bad",initial.sale_types.map(type=>({...type,enabled:false})),
    [...initial.sale_types,initial.sale_types[0]],initial.sale_types.slice(1),
    initial.sale_types.map(type=>({...type,code:"Bad Code"})),
    initial.sale_types.map(type=>({...type,name:" "})),
    initial.sale_types.map(type=>({...type,enabled:1}))])await put(types);
  await put(initial.sale_types,400,{business_id:"cafe"});
  await f.manage("POST",{},405);
  await f.manage("GET",undefined,401,null);
  await f.manage("GET",undefined,401,f.discovery);
  const staff=f.business+"-staff";await account(staff,f.business,"editor");
  const editor=(await status(await request("/api/auth/login",null,"POST",{
    email:emailFor(staff),passwordProof:proofFor(emailFor(staff)),authVersion:version,
  }),200)).token;
  await f.manage("GET",undefined,403,editor);
  await f.manage("PUT",{revision:initial.revision,sale_types:initial.sale_types},403,editor);
  assert.deepEqual((await f.manage()).sale_types,initial.sale_types);
  assert.ok(!(await status(await request(setup+"/sale-types",admin),200)).sale_types.some(type=>type.code==="drive_through"));
  const a=await f.profile("Default pickup",{default_sale_type:"pickup"});
  await put(initial.sale_types.map(type=>({...type,enabled:type.code!=="pickup"})),409);
  const changed=await f.patch(a,{default_sale_type:"delivery"});
  const disabled=await put(initial.sale_types.map(type=>({...type,enabled:type.code!=="pickup"})),200);
  assert.equal(disabled.sale_types.find(type=>type.code==="pickup").enabled,false);
  for(const value of ["pickup","missing","drive_through",null,123,""])
    await f.patch(changed,{default_sale_type:value},400);
  await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id=?",JSON.stringify(["posSaleTypes"]),f.business).run();
  await f.manage("GET",undefined,403);
  await f.manage("PUT",{revision:disabled.revision,sale_types:disabled.sale_types},403);
  assert.equal((await f.options()).sale_types.length,4);
});

test("sales persist explicit and default types through edits, checkout, split and reversal",async()=>{
  const f=await saleTypeFixture("sale-types-sales");
  const profile=await f.profile("Delivery default",{default_sale_type:"delivery"});
  const token=await start(profile,f.discovery);
  const first=await write(token,"/sales",{lines:[f.line]});
  assert.equal(first.sale_type,"delivery");assert.equal(first.sale_type_name,"Delivery");
  const explicit=await write(token,"/sales",{lines:[f.line],sale_type:"pickup"});
  assert.equal(explicit.sale_type,"pickup");
  const updated=await write(token,"/sales/"+explicit.id,{revision:explicit.revision,sale_type:"take_away"},200,randomUUID(),"PATCH");
  assert.equal(updated.sale_type,"take_away");
  await f.patch(profile,{default_sale_type:"dine_in"});
  const edited=await write(token,"/sales/"+first.id,{revision:first.revision,note:"Keep fulfillment"},200,randomUUID(),"PATCH");
  assert.equal(edited.sale_type,"delivery");
  for(const sale_type of ["foreign_code",null,1,""])
    await write(token,"/sales",{lines:[f.line],sale_type},400);
  const paid=await write(token,"/sales/"+edited.id+"/checkout",{
    revision:edited.revision,expected_total_minor:edited.total_minor,payments:[f.tender(edited.total_minor)],
  },200);
  assert.equal(paid.sale_type,"delivery");
  const reversed=await write(token,"/sales/"+paid.id+"/reverse",{reason:"Test reversal"});
  assert.equal(reversed.sale_type,"delivery");
  const id=randomUUID();
  const submitted=await write(token,"/sales/"+id+"/submit",{lines:[{...f.line,quantity:2}],sale_type:"pickup"});
  const other=randomUUID();
  await write(token,"/sales/"+id+"/split",{expected_total_minor:submitted.total_minor,
    line_keys:submitted.lines.map(line=>line.line_key),parts:[
      {id,quantities:[1000],total_minor:200},{id:other,quantities:[1000],total_minor:200},
    ]},200);
  for(const bill of [id,other])assert.equal((await read(token,"/sales/"+bill)).sale_type,"pickup");
  const list=await adminWrite("/sales?sale_type=pickup","GET",undefined,200,f.token);
  assert.deepEqual(list.sales.map(row=>row.id).toSorted(),[id,other].toSorted());
  assert.ok(list.sales.every(row=>row.sale_type_name==="Pickup"));
  assert.ok((await read(token,"/sales?sale_type=pickup")).sales.every(row=>row.sale_type==="pickup"));
});

test("disabled sale types preserve existing bills and pending profile defaults remain protected",async()=>{
  const f=await saleTypeFixture("sale-types-disabled");
  const profile=await f.profile("Old pickup",{default_sale_type:"pickup"});
  const token=await start(profile,f.discovery);
  const old=await write(token,"/sales",{lines:[f.line]});
  const queued=await f.patch(profile,{default_sale_type:"delivery"});
  assert.equal(queued.config.default_sale_type,"pickup");
  assert.equal(queued.pending_config.default_sale_type,"delivery");
  let master=await f.manage();
  const disable=code=>master.sale_types.map(type=>({...type,enabled:type.code!==code}));
  await f.manage("PUT",{revision:master.revision,sale_types:disable("delivery")},409);
  await f.manage("PUT",{revision:master.revision,sale_types:disable("pickup")},409);
  const paid=await write(token,"/sales/"+old.id+"/checkout",{
    revision:old.revision,expected_total_minor:old.total_minor,payments:[f.tender(old.total_minor)],
  },200);
  assert.equal((await read(token,"/context")).profile.config.default_sale_type,"delivery");
  master=await f.manage("PUT",{revision:master.revision,sale_types:disable("pickup")});
  await write(token,"/sales",{lines:[f.line],sale_type:"pickup"},400);
  const reversal=await write(token,"/sales/"+paid.id+"/reverse",{reason:"Preserve disabled type"});
  assert.equal(reversal.sale_type,"pickup");
  assert.equal((await write(token,"/sales",{lines:[f.line]})).sale_type,"delivery");
});


test("offline sale imports retain known disabled types and validate unknown types",async(t)=>{
  const f=await saleTypeFixture("sale-types-offline");
  const profile=await f.profile("Offline takeaway",{default_sale_type:"take_away",allowed_sale_types:["take_away"]});
  const token=await start(profile,f.discovery);
  const master=await f.manage();
  await f.manage("PUT",{revision:master.revision,sale_types:master.sale_types.map(type=>({...type,enabled:type.code!=="pickup"}))});
  const key=generateKeyPairSync("ed25519").publicKey.export({format:"jwk"}).x;
  await write(token,"/devices",{device_id:randomUUID(),device_name:"Sale types import",public_key:Buffer.from(key,"base64url").toString("hex")});
  const {epoch}=await write(token,"/store-authority",{});
  const context=await read(token,"/context");
  const payload={currency:"USD",exchange_rate:"4000",tax_mode:"disabled",tax_rate_bps:0,
    table_mode:"disabled",customer_id:"walkin_"+f.business,customer_name:"Walk-in",
    expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null},
    lines:[{line_key:"import-line",product_id:f.product,product_name:"Coffee",price_list_id:"",
      quantity:1,unit_price_minor:200,subtotal_minor:200,discount_minor:0,tax_minor:0,total_minor:200}],
    total_minor:200,payment_types:context.payment_types,payments:[f.tender(200)],receipt:{business_name:f.business,template:{show_tax:false},copies:1},sale_type:"pickup"};
  const event=(sequence,body)=>({epoch,sequence,kind:"checkout",resource_id:randomUUID(),occurred_at:new Date().toISOString(),
    settings:{working_day_enabled:false,cashier_shift_enabled:false},payload:body});
  await write(token,"/store-operations",event(1,{...payload,sale_type:"foreign_type"}),400);
  assert.equal((await read(token,"/store-authority")).authority.last_sequence,0);
  const input=event(1,payload),command=randomUUID();
  const saved=await write(token,"/store-operations",input,201,command);
  assert.equal(saved.sale_type,"pickup");
  assert.deepEqual(await write(token,"/store-operations",input,201,command),saved);
  const {sale_type:omitted,...legacy}=payload;
  assert.equal((await write(token,"/store-operations",event(2,legacy))).sale_type,"take_away");
  const tableless = { ...payload, table_mode: "required", table_id: null };
  await write(token, "/store-operations", event(3, { ...tableless, sale_type: "dine_in" }), 400);
  await write(token, "/store-operations", event(3, { ...tableless, sale_type_requires_table: true }), 400);
  assert.equal((await write(token, "/store-operations", event(3, tableless))).sale_type, "pickup");
  const noTableRequired = { ...tableless, sale_type: "dine_in", sale_type_requires_table: false };
  assert.equal((await write(token, "/store-operations", event(4, noTableRequired))).sale_type, "dine_in");
  await write(token,"/store-authority",{epoch,last_sequence:4},200,randomUUID(),"DELETE");
});


async function seriesFixture(name) {
  const f=await saleTypeFixture(name);
  const manage=(path="",method="GET",body,expected=200,token=f.token)=>adminWrite("/document-series"+path,method,body,expected,token);
  const create=(changes={})=>manage("","POST",{name:"Sale numbers",table_name:"sales",template:name.toUpperCase()+"-{YYYYMMDD}-",reset:"daily",digits:4,...changes},201);
  const get=id=>manage("/"+id);
  return {...f,manage,create,get};
}

test("Admin sale form shares document-series counters with POS and allows linked duplicate manual numbers", async () => {
  const f = await seriesFixture('admin-sale-numbering');
  const series = await f.create({ template: 'BACK-{YYYY}-', reset: 'yearly' });
  const base = setup + '/sales';
  const options = await status(await request(base + '/form-options', f.token), 200);
  assert.ok(options.document_series.some(row => row.id === series.id));
  assert.ok(options.document_series.every(row => row.table_name === 'sales'));
  const customer = options.customers.find(row => row.is_walk_in);
  const body = { branch_id: f.branch, profile_id: null, customer_id: customer.id, sale_type: 'take_away',
    posting_date: '2026-12-02', document_series_id: series.id, document_number: null,
    lines: [{ ...f.line, line_key: 'numbered-item' }], payments: [] };
  const key = randomUUID();
  const first = await status(await request(base, f.token, 'POST', body, key), 201);
  assert.equal(first.document_number, 'BACK-2026-0001');
  assert.equal(first.document_series_id, series.id);
  assert.equal((await status(await request(base, f.token, 'POST', body, key), 201)).id, first.id);
  assert.equal((await f.get(series.id)).current, 1);
  const nativeProfile = await f.profile('Shared series register', { sale_series_id: series.id });
  const native = await start(nativeProfile, f.discovery);
  let posSale = await write(native, '/sales', { lines: [f.line], posting_date: '2026-12-02' });
  posSale = await write(native, '/sales/' + posSale.id + '/checkout', {
    revision: posSale.revision, expected_total_minor: posSale.total_minor, payments: [f.tender(posSale.total_minor)],
  }, 200);
  assert.equal(posSale.document_number, 'BACK-2026-0002');
  const third = await status(await request(base, f.token, 'POST', body, randomUUID()), 201);
  assert.equal(third.document_number, 'BACK-2026-0003');
  const manualBody = { ...body, document_number: 'MANUAL-42' };
  const manual = await status(await request(base, f.token, 'POST', manualBody, randomUUID()), 201);
  const otherBranch = options.branches.find(branch => branch.id !== f.branch);
  assert.ok(otherBranch);
  const duplicate = await status(await request(base, f.token, 'POST', { ...manualBody, branch_id: otherBranch.id }, randomUUID()), 201);
  assert.equal(duplicate.document_number, 'MANUAL-42');
  assert.equal(duplicate.duplicate_count, 1);
  assert.equal(duplicate.duplicate_sales[0].id, manual.id);
  assert.equal((await f.get(series.id)).current, 3, 'manual numbers do not consume the automatic counter');
  for (const suffix of ['', '/form']) {
    const opened = await status(await request(base + '/' + manual.id + suffix, f.token), 200);
    assert.equal(opened.duplicate_count, 1);
    assert.equal(opened.duplicate_sales[0].id, duplicate.id);
  }
  const matches = await status(await request(base + '/document-number-matches?document_number=manual-42&exclude_id=' + manual.id, f.token), 200);
  assert.equal(matches.duplicate_count, 1);
  assert.equal(matches.duplicate_sales[0].id, duplicate.id);
  const changed = await status(await request(base + '/' + duplicate.id + '/form', f.token, 'PATCH', {
    ...manualBody, branch_id: otherBranch.id, revision: duplicate.revision, document_number: 'MANUAL-43',
  }, randomUUID()), 200);
  assert.equal(changed.duplicate_count, 0);
  assert.equal((await status(await request(base + '/' + manual.id, f.token), 200)).duplicate_count, 0);
  const foreign = await seriesFixture('admin-numbering-other');
  const foreignOptions = await status(await request(base + '/form-options', foreign.token), 200);
  await status(await request(base, foreign.token, 'POST', { ...manualBody, branch_id: foreign.branch,
    document_series_id: undefined, customer_id: foreignOptions.customers.find(row => row.is_walk_in).id,
    lines: [{ ...foreign.line, line_key: 'foreign-line' }],
  }, randomUUID()), 201);
  assert.equal((await status(await request(base + '/document-number-matches?document_number=MANUAL-42&exclude_id=' + manual.id, f.token), 200)).duplicate_count, 0);
  await status(await request(base, f.token, 'POST', { ...body, document_series_id: foreignOptions.document_series[0].id }, randomUUID()), 404);
  const wrongTable = (await f.manage()).document_series.find(row => row.table_name === 'working_days');
  await status(await request(base, f.token, 'POST', { ...body, document_series_id: wrongTable.id }, randomUUID()), 404);
  await status(await request(base + '/document-number-matches?document_number=MANUAL-42', null), 401);
});
test("document series CRUD validates templates, is tenant isolated and supports safe manual resets",async()=>{
  const f=await seriesFixture("series-crud");
  const initial=await f.manage();assert.equal(initial.document_series.length,3);
  assert.ok(initial.document_series.every(row=>row.business_id===f.business));
  const row=await f.create();assert.equal(row.current,0);assert.match(row.next_number,/-0001$/);
  assert.equal(row.minimum_current,0);
  const twenty=await f.manage("/"+row.id+"/reset","POST",{revision:row.revision,expected_current:0,current:20});
  assert.match(twenty.next_number,/-0021$/);
  const zero=await f.manage("/"+row.id+"/reset","POST",{revision:twenty.revision,expected_current:20,current:0});
  assert.equal(zero.current,0);
  await f.manage("/"+row.id+"/reset","POST",{revision:twenty.revision,expected_current:20,current:0},409);
  await f.manage("/"+row.id,"PATCH",{revision:row.revision,name:"Stale"},409);
  for(const values of [{template:"BAD-{bad}-"},{digits:0},{digits:13},{reset:"weekly"},{table_name:"users"},{template:"INV-{YYYY"},{template:"INV-{YY}-"},{template:" "},{template:"x".repeat(81)}])await f.manage("","POST",{name:"Invalid",table_name:"sales",template:"INV-{YYYYMMDD}-",reset:"daily",digits:4,...values},400);
  const other=await seriesFixture("series-crud-other");
  await f.manage("/"+row.id,"GET",undefined,404,other.token);
  await f.manage("/"+row.id,"PATCH",{revision:zero.revision,name:"Forged",business_id:other.business},400);
  await f.manage("/"+row.id,"DELETE",undefined,404,other.token);
  const order=await f.create({name:"Future order series",table_name:"orders",template:"ORD-{YYYYMM}-",reset:"monthly"});
  assert.equal(order.table_name,"orders");
  await f.manage("/"+order.id,"DELETE");await f.manage("/"+order.id,"GET",undefined,404);
  await f.manage("/"+row.id,"DELETE");
  await status(await request("/api/admin/branches/"+f.branch+"/settings",f.token),404);
});

test("document series profile selections require matching business and table, including pending settings",async()=>{
  const f=await seriesFixture("series-profile"),foreign=await seriesFixture("series-profile-foreign");
  const rows=(await f.manage()).document_series;
  const wd=rows.find(row=>row.table_name==="working_days"),sale=rows.find(row=>row.table_name==="sales");
  for(const config of [{sale_series_id:null},{working_day_enabled:true,working_day_series_id:null},{working_day_enabled:true,cashier_shift_series_id:null},{cashier_shift_enabled:true,cashier_shift_series_id:null},{sale_series_id:wd.id},{sale_series_id:foreign.settings.sale_series_id},{allow_close_working_day:"yes"},{sale_document_number_on:"submit"}]) {
    await adminWrite("/profiles","POST",{name:"Invalid series",branch_id:f.branch,config:{...f.settings,...config}},400,f.token);
  }
  const profile=await f.profile("Main register",{working_day_enabled:true});
  assert.equal(profile.config.sale_series_id,sale.id);
  await f.manage("/"+sale.id,"DELETE",undefined,409);
  await f.manage("/"+sale.id,"PATCH",{revision:sale.revision,table_name:"orders"},409);
  const token=await start(profile,f.discovery);
  const day=await write(token,"/working-days",{});assert.match(day.document_number,/^WD-/);
  const custom=await f.create();
  // Opening a bill stages this config instead of removing the active selection.
  await write(token,"/sales",{lines:[f.line]});
  const saved=await f.patch(profile,{sale_series_id:custom.id});
  assert.equal(saved.pending_config.sale_series_id,custom.id);
  await f.manage("/"+custom.id,"DELETE",undefined,409);
});

test("changing numbering to close order applies while a bill is open",async()=>{
  const f=await seriesFixture("live-number-timing");
  const profile=await f.profile("Register",{sale_document_number_on:"print_bill"});
  const session=await start(profile,f.discovery);
  const draft=await write(session,"/sales",{lines:[f.line]});
  const edited=await f.patch(profile,{sale_document_number_on:"close_order"});
  assert.equal(edited.pending_config.sale_document_number_on,"close_order");
  const context=await read(session,"/context");
  assert.equal(context.profile.config.sale_document_number_on,"close_order");
  const requested=await write(session,`/sales/${draft.id}/request-bill`,{revision:draft.revision},200);
  assert.equal(requested.document_number,null);
  const closed=await write(session,`/sales/${draft.id}/checkout`,{revision:requested.revision,expected_total_minor:requested.total_minor,payments:[f.tender(requested.total_minor)]},200);
  assert.ok(closed.document_number);
});

test("sale document numbers follow print or close timing, stay stable, and share a counter across profiles",async()=>{
  const f=await seriesFixture("series-timing"),series=await f.create();
  const printProfile=await f.profile("Print numbering",{sale_series_id:series.id,sale_document_number_on:"print_bill"});
  const closeProfile=await f.profile("Close numbering",{sale_series_id:series.id,sale_document_number_on:"close_order"});
  const a=await start(printProfile,f.discovery),b=await start(closeProfile,f.discovery);
  const draft=await write(a,"/sales",{lines:[f.line]});assert.equal(draft.document_number,null);
  let first=await write(a,`/sales/${draft.id}/submit`,{revision:draft.revision},200);assert.equal(first.document_number,null);
  first=await write(a,`/sales/${first.id}/request-bill`,{revision:first.revision},200);assert.match(first.document_number,/-0001$/);
  const number=first.document_number;
  first=await write(a,`/sales/${first.id}/cancel-print-bill`,{revision:first.revision,reason:"Add item"},200);
  first=await write(a,`/sales/${first.id}/request-bill`,{revision:first.revision},200);assert.equal(first.document_number,number);
  await write(a,`/sales/${first.id}/checkout`,{revision:first.revision,expected_total_minor:first.total_minor,payments:[f.tender(first.total_minor)]},200);
  let second=await write(b,"/sales",{lines:[f.line]});
  second=await write(b,`/sales/${second.id}/request-bill`,{revision:second.revision},200);assert.equal(second.document_number,null);
  second=await write(b,`/sales/${second.id}/checkout`,{revision:second.revision,expected_total_minor:second.total_minor,payments:[f.tender(second.total_minor)]},200);assert.match(second.document_number,/-0002$/);
  const third=await write(a,"/sales",{lines:[f.line]});
  const body={revision:third.revision,expected_total_minor:third.total_minor,payments:[f.tender(third.total_minor)]},key=randomUUID();
  const paid=await write(a,`/sales/${third.id}/checkout`,body,200,key);assert.match(paid.document_number,/-0003$/);
  assert.deepEqual(await write(a,`/sales/${third.id}/checkout`,body,200,key),paid);
  const reverse=await write(a,`/sales/${paid.id}/reverse`,{reason:"Return"});assert.match(reverse.document_number,/-0004$/);
  const updated=await f.get(series.id);assert.equal(updated.current,4);
  const reset=await f.manage("/"+series.id+"/reset","POST",{revision:updated.revision,expected_current:4,current:0});
  assert.equal(reset.current,0);assert.equal(reset.allow_duplicate_numbers,true);assert.match(reset.warning,/duplicate/);assert.match(reset.next_number,/-0001$/);
  for (const [session,expected] of [[a,true],[b,false]]) {
    const requested=await write(session,`/sales/${randomUUID()}/submit`,{lines:[f.line],request_bill:true});
    assert.equal(Boolean(requested.document_number),expected);
  }
});

test("document ranges reserve atomically across profiles and old claims retain their formatting after edits",async()=>{
  const f=await seriesFixture("series-ranges"),series=await f.create({template:"RANGE-",reset:"continues"});
  const p=await f.profile("A",{sale_series_id:series.id}),q=await f.profile("B",{sale_series_id:series.id});
  const a=await start(p,f.discovery),b=await start(q,f.discovery);
  const context=await read(a,"/context"),date=context.local_date;
  const reserve=async(token,id=randomUUID(),revision=context.document_numbering.revision,expected=200)=>write(token,"/document-number-ranges",{kind:"sale",business_date:date,request_id:id,revision},expected);
  const requestId=randomUUID(),first=(await reserve(a,requestId)).range;
  assert.equal(first.first_value,1);assert.equal(first.last_value,256);
  assert.deepEqual((await reserve(a,requestId)).range,first);
  const concurrentId=randomUUID();
  const replayed=await Promise.all([reserve(a,concurrentId),reserve(a,concurrentId)]);
  assert.deepEqual(replayed[0],replayed[1]);
  const ranges=await Promise.all([reserve(a),reserve(b),reserve(a),reserve(b)]);
  assert.deepEqual(ranges.map(row=>row.range.first_value).sort((x,y)=>x-y),[513,769,1025,1281]);
  let row=await f.get(series.id);assert.equal(row.current,1536);assert.equal(row.minimum_current,0);assert.equal(row.previous_highest,1536);
  await f.manage("/"+series.id+"/reset","POST",{revision:row.revision,expected_current:0,current:1700},409);
  row=await f.manage("/"+series.id+"/reset","POST",{revision:row.revision,expected_current:1536,current:1700});
  await reserve(a,randomUUID(),context.document_numbering.revision,409);
  assert.deepEqual((await reserve(a,requestId)).range,first);
  row=await f.manage("/"+series.id,"PATCH",{revision:row.revision,template:"NEW-{YYYYMM}-",reset:"monthly"});
  const bill=await write(a,"/sales",{lines:[f.line]});
  const paid=await write(a,`/sales/${bill.id}/checkout`,{revision:bill.revision,expected_total_minor:bill.total_minor,payments:[f.tender(bill.total_minor)],document_claim:{range_id:first.id,ordinal:7}},200);
  assert.equal(paid.document_number,"RANGE-0007");
  const fresh=await read(a,"/context");
  const next=(await reserve(a,randomUUID(),fresh.document_numbering.revision)).range;
  assert.equal(next.first_value,1);assert.match(next.prefix,/^NEW-/);
  const foreign=await seriesFixture("series-range-foreign");
  const fp=await foreign.profile("Foreign"),ft=await start(fp,foreign.discovery),fb=await write(ft,"/sales",{lines:[foreign.line]});
  const denied=await write(ft,`/sales/${fb.id}/checkout`,{revision:fb.revision,expected_total_minor:fb.total_minor,payments:[foreign.tender(fb.total_minor)],document_claim:{range_id:first.id,ordinal:8}},409);
  assert.equal(denied.code,"INVALID_DOCUMENT_RANGE");assert.equal((await read(ft,`/sales/${fb.id}`)).status,"open");
});

test("store sync preserves usable offline numbers and replaces invalid reservations after a reset", async () => {
  const f = await seriesFixture("offline-numbering-reset");
  const profile = await f.profile("Offline register", {
    working_day_enabled: true,
    cashier_shift_enabled: true,
    sale_document_number_on: "close_order",
  });
  const token = await start(profile, f.discovery);
  const publicKey = generateKeyPairSync("ed25519").publicKey.export({ format: "jwk" }).x;
  await write(token, "/devices", {
    device_id: randomUUID(),
    device_name: "Numbering reset register",
    public_key: Buffer.from(publicKey, "base64url").toString("hex"),
  });
  const { epoch } = await write(token, "/store-authority", {});
  const context = await read(token, "/context");
  const date = context.local_date;
  const reserve = async kind => {
    const { document_numbering } = await read(token, "/context");
    return (await write(token, "/document-number-ranges", {
      kind, business_date: date, request_id: randomUUID(), revision: document_numbering.revision,
    }, 200)).range;
  };
  const [oldDay, oldShift, oldSale] = await Promise.all([
    reserve("working_day"), reserve("cashier_shift"), reserve("sale"),
  ]);
  const document = range => ({
    document_number: range.prefix + String(range.first_value).padStart(range.digits, "0"),
    document_claim: { range_id: range.id, ordinal: range.first_value },
  });
  const event = (sequence, kind, payload) => ({
    epoch, sequence, kind, resource_id: randomUUID(), occurred_at: new Date().toISOString(),
    settings: { working_day_enabled: true, cashier_shift_enabled: true },
    payload,
  });
  const send = (entry, expected = 201, key = randomUUID()) =>
    write(token, "/store-operations", entry, expected, key);
  const openDay = event(1, "open_day", document(oldDay));
  const dayKey = randomUUID();
  await prepare("DELETE FROM pos_document_ranges WHERE profile_id=?", profile.id).run();

  await prepare(
    `UPDATE document_series SET current=0,current_period='',counter_epoch=counter_epoch+1,
      revision=revision+1,allow_duplicate_numbers=1 WHERE business_id=?`,
    f.business,
  ).run();
  const freshSale = await reserve("sale");
  const day = await send(openDay, 201, dayKey);
  assert.equal(day.id, openDay.resource_id);
  assert.equal(day.document_number, openDay.payload.document_number);
  assert.deepEqual(await send(openDay, 201, dayKey), day);

  const shiftPayload = { ...document(oldShift), payment_types: context.payment_types };
  const openShift = event(2, "open_shift", shiftPayload);
  const shift = await send(openShift);
  assert.equal(shift.id, openShift.resource_id);
  assert.equal(shift.document_number, openShift.payload.document_number);
  assert.equal(shift.working_day_id, day.id);

  const payment = {
    currency: "USD", exchange_rate: "4000", tax_mode: "disabled", tax_rate_bps: 0,
    table_mode: "disabled", customer_id: "walkin_" + f.business, customer_name: "Walk-in",
    expected_context: { business_date: date, working_day_id: day.id, shift_id: shift.id },
    lines: [{ line_key: "numbered-line", product_id: f.product, product_name: "Coffee",
      price_list_id: "", quantity: 1, unit_price_minor: 200, subtotal_minor: 200,
      discount_minor: 0, tax_minor: 0, total_minor: 200 }],
    total_minor: 200, payment_types: context.payment_types, payments: [f.tender(200)],
    receipt: { business_name: f.business, template: { show_tax: false }, copies: 1 },
  };
  const checkout = event(3, "checkout", { ...payment, ...document(oldSale) });
  const checkoutKey = randomUUID();
  const offline = await send(checkout, 201, checkoutKey);
  assert.deepEqual(await send(checkout, 201, checkoutKey), offline);
  const fresh = await send(event(4, "checkout", { ...payment, ...document(freshSale) }));
  assert.notEqual(offline.id, fresh.id);
  assert.equal(offline.document_number, checkout.payload.document_number);
  assert.equal(offline.document_number, fresh.document_number);
  const otherKind = await reserve("cashier_shift");
  const originalReference = "OFFLINE-0042";
  const invalid = event(5, "checkout", {
    ...payment, document_number: originalReference,
    document_claim: document(otherKind).document_claim,
  });
  const recoveryKey = randomUUID();
  const recovered = await send(invalid, 201, recoveryKey);
  assert.deepEqual(await send(invalid, 201, recoveryKey), recovered);
  assert.equal(recovered.id, invalid.resource_id);
  assert.notEqual(recovered.document_number, originalReference);
  assert.notEqual(recovered.document_number, document(otherKind).document_number);
  assert.notEqual(recovered.document_number, fresh.document_number);
  const found = await adminWrite("/sales?query=" + originalReference, "GET", undefined, 200, f.token);
  assert.deepEqual(found.sales.map(sale => sale.id), [recovered.id]);

  const staleOrdinal = event(6, "checkout", {
    ...payment, document_number: "OFFLINE-9999",
    document_claim: { range_id: freshSale.id, ordinal: 9999 },
  });
  const replaced = await send(staleOrdinal);
  assert.notEqual(replaced.document_number, "OFFLINE-9999");
  assert.notEqual(replaced.document_number, recovered.document_number);

  for (const sale of [offline, fresh, recovered, replaced]) {
    assert.equal(sale.status, "paid");
    assert.equal(sale.shift_id, shift.id);
    assert.equal(sale.payments.length, 1);
    assert.equal(sale.payments[0].amount_minor, 200);
  }
  assert.equal((await read(token, "/store-authority")).authority.last_sequence, 6);
  const automaticRanges = await prepare(
    "SELECT resource_id FROM sales s JOIN (SELECT substr(id,11) AS resource_id FROM pos_document_ranges WHERE profile_id=? AND kind='sale' AND id LIKE 'auto:sale:%') r ON r.resource_id=s.id ORDER BY resource_id",
    profile.id,
  ).all();
  assert.deepEqual(automaticRanges.results.map(row => row.resource_id).sort(), [invalid.resource_id, staleOrdinal.resource_id].sort());
});

test("document series reset daily, monthly and yearly independently of continuous counters",async()=>{
  const f=await seriesFixture("series-periods");
  const date=new Intl.DateTimeFormat("en-CA",{timeZone:"Asia/Phnom_Penh",year:"numeric",month:"2-digit",day:"2-digit"}).format(new Date());
  const future={daily:new Date(Date.parse(date+"T12:00:00Z")+86400000).toISOString().slice(0,10),monthly:date.slice(0,5)+String(Number(date.slice(5,7))%12+1).padStart(2,"0")+"-01",yearly:String(Number(date.slice(0,4))+1)+"-01-01",continues:new Date(Date.parse(date+"T12:00:00Z")+86400000).toISOString().slice(0,10)};
  if(future.monthly<date)future.monthly=String(Number(date.slice(0,4))+1)+"-01-01";
  for(const reset of ["daily","monthly","yearly","continues"]) {
    const template=reset==="continues"?"CONT-":reset==="daily"?"DAY-{YYYYMMDD}-":reset==="monthly"?"MONTH-{YYYYMM}-":"YEAR-{YYYY}-";
    const series=await f.create({name:reset,template,reset}),profile=await f.profile(reset,{sale_series_id:series.id}),token=await start(profile,f.discovery),context=await read(token,"/context");
    const reserve=async business_date=>(await write(token,"/document-number-ranges",{kind:"sale",business_date,request_id:randomUUID(),revision:context.document_numbering.revision},200)).range;
    const first=await reserve(context.local_date),later=await reserve(future[reset]),back=await reserve(context.local_date);
    assert.equal(first.first_value,1);assert.equal(later.first_value,reset==="continues"?257:1);assert.equal(back.first_value,reset==="continues"?513:257);
  }
});

test("POS profile close-working-day control is enforced by the API without blocking an allowed register",async()=>{
  const f=await seriesFixture("series-close-day");
  const restricted=await f.profile("Cannot close",{working_day_enabled:true,cashier_shift_enabled:true,allow_close_working_day:false});
  const allowed=await f.profile("Can close",{working_day_enabled:true,allow_close_working_day:true});
  const a=await start(restricted,f.discovery),b=await start(allowed,f.discovery);
  const day=await write(a,"/working-days",{});assert.match(day.document_number,/^WD-/);
  const shift=await write(a,"/cashier-shifts",{working_day_id:day.id,opening_floats:[]});assert.match(shift.document_number,/^SH-/);
  const denied=await write(a,`/working-days/${day.id}/close`,{},403);assert.equal(denied.code,"PROFILE_WORKING_DAY_CLOSE_FORBIDDEN");
  await write(b,`/working-days/${day.id}/close`,{},409);
  await closeShift(a,shift,await reconciliation(a,shift));
  assert.ok((await write(b,`/working-days/${day.id}/close`,{},200)).closed_at);
});

test("document series counter exhaustion rolls back reservations",async()=>{
  const f=await seriesFixture("series-exhaust"),series=await f.create({template:"EXHAUST-",reset:"continues",current:999999999999});
  const profile=await f.profile("Exhausted",{sale_series_id:series.id}),token=await start(profile,f.discovery),context=await read(token,"/context");
  const result=await write(token,"/document-number-ranges",{kind:"sale",request_id:randomUUID(),business_date:context.local_date,revision:context.document_numbering.revision},409);
  assert.equal(result.code,"DOCUMENT_SERIES_EXHAUSTED");assert.equal((await f.get(series.id)).current,999999999999);
  assert.equal(await prepare("SELECT count(*) AS count FROM pos_document_ranges WHERE series_id=?",series.id).first("count"),0);
});


test("document series management enforces Admin Control role, page access and shared counters across branches",async()=>{
  const f=await seriesFixture("series-access");
  await f.manage("","GET",undefined,401,null);
  const staff=f.business+"-staff";await account(staff,f.business,"editor");
  const staffToken=(await status(await request("/api/auth/login",null,"POST",{email:emailFor(staff),passwordProof:proofFor(emailFor(staff)),authVersion:version}),200)).token;
  await f.manage("","GET",undefined,403,staffToken);
  await f.manage("","GET",undefined,401,f.discovery);
  await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id=?",JSON.stringify(["documentSeries"]),f.business).run();
  await f.manage("","GET",undefined,403);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[]' WHERE id=?",f.business).run();
  const series=await f.create({template:"SHARED-",reset:"continues"});
  const another=await f.create({name:"Another series with the same prefix",template:"SHARED-",reset:"continues"});
  const branch=(await f.options()).branches.find(row=>row.id!==f.branch).id;
  const a=await f.profile("Main",{sale_series_id:series.id});
  const b=await adminWrite("/profiles","POST",{name:"Other branch",branch_id:branch,config:{...f.settings,sale_series_id:series.id}},201,f.token);
  const c=await f.profile("Other series",{sale_series_id:another.id});
  const tokens=await Promise.all([a,b,c].map(profile=>start(profile,f.discovery)));
  const paid=[];
  for(const token of tokens){const bill=await write(token,"/sales",{lines:[f.line]});paid.push(await write(token,`/sales/${bill.id}/checkout`,{revision:bill.revision,expected_total_minor:bill.total_minor,payments:[f.tender(bill.total_minor)]},200));}
  assert.deepEqual(paid.map(sale=>sale.document_number),["SHARED-0001","SHARED-0002","SHARED-0003"]);
  assert.equal((await f.get(series.id)).current,2);assert.equal((await f.get(another.id)).current,3);
});


test("document series protect assigned rows while preserving business deletion cascades",async()=>{
  const f=await seriesFixture("series-cascade");
  await f.profile("Existing profile");
  await prepare("DELETE FROM businesses WHERE id=?",f.business).run();
  assert.equal(await prepare("SELECT count(*) AS count FROM document_series WHERE business_id=?",f.business).first("count"),0);
  assert.equal(await prepare("SELECT count(*) AS count FROM pos_profiles WHERE business_id=?",f.business).first("count"),0);
});


test("profile allowed sale types validate and round trip without changing legacy all-types behavior",async()=>{
  const f=await saleTypeFixture("allowed-types-settings");
  const legacy=await f.profile("All types");assert.equal(legacy.config.allowed_sale_types,null);
  const legacyToken=await start(legacy,f.discovery);
  assert.deepEqual((await read(legacyToken,"/context")).allowed_sale_types.map(type=>type.code),["dine_in","take_away","delivery","pickup"]);
  const profile=await f.profile("Delivery counter",{allowed_sale_types:["delivery","pickup"]});
  assert.equal(profile.config.default_sale_type,"delivery");
  assert.deepEqual(profile.config.allowed_sale_types,["delivery","pickup"]);
  const token=await start(profile,f.discovery),context=await read(token,"/context");
  assert.deepEqual(context.profile.config.allowed_sale_types,["delivery","pickup"]);
  assert.deepEqual(context.allowed_sale_types.map(type=>[type.code,type.name]),[["delivery","Delivery"],["pickup","Pickup"]]);
  assert.equal(context.business.sale_types.length,4);
  assert.deepEqual((await adminWrite("/profiles/"+profile.id,"GET",undefined,200,f.token)).config.allowed_sale_types,["delivery","pickup"]);
  const {allowed_sale_types:omitted,...oldClientConfig}=profile.config;
  const preserved=await adminWrite("/profiles/"+profile.id,"PATCH",{config:oldClientConfig},200,f.token);
  assert.deepEqual(preserved.config.allowed_sale_types,["delivery","pickup"]);
  const invalidLists=[[],["pickup","pickup"],["UNKNOWN"],[null],[123],"pickup",false,{},Array.from({length:51},()=>"pickup"),["not_in_business"]];
  for(const allowed_sale_types of invalidLists)await f.patch(profile,{allowed_sale_types},400);
  await f.patch(profile,{allowed_sale_types:["pickup"],default_sale_type:"delivery"},400);
  await f.patch(profile,{allowed_sale_types:["pickup"]},400);
  assert.deepEqual((await adminWrite("/profiles/"+profile.id,"GET",undefined,200,f.token)).config.allowed_sale_types,["delivery","pickup"]);
  const cleared=await f.patch(profile,{allowed_sale_types:null});assert.equal(cleared.config.allowed_sale_types,null);
  assert.equal((await read(token,"/context")).allowed_sale_types.length,4);
  const foreign=await saleTypeFixture("allowed-types-foreign");const master=await foreign.manage();
  await foreign.manage("PUT",{revision:master.revision,sale_types:[...master.sale_types,{code:"private_type",name:"Private",enabled:true,sort_order:4}]});
  await f.patch(cleared,{allowed_sale_types:["private_type"],default_sale_type:"private_type"},400);
});

test("profile allowed sale types reject new selections while saved bills and pending settings retain their type",async()=>{
  const f=await saleTypeFixture("allowed-types-sales");
  const profile=await f.profile("Dine in and takeaway",{allowed_sale_types:["dine_in","take_away"],default_sale_type:"dine_in"});
  const token=await start(profile,f.discovery);
  await write(token,"/sales",{lines:[f.line],sale_type:"delivery"},400);
  await write(token,"/sales/"+randomUUID()+"/submit",{lines:[f.line],sale_type:"pickup"},400);
  const sale=await write(token,"/sales",{lines:[f.line],sale_type:"take_away"});
  await write(token,"/sales/"+sale.id,{revision:sale.revision,sale_type:"pickup"},400,randomUUID(),"PATCH");
  await write(token,"/sales/"+sale.id+"/checkout",{revision:sale.revision,sale_type:"delivery",expected_total_minor:sale.total_minor,payments:[f.tender(sale.total_minor)]},400);
  assert.equal((await read(token,"/sales/"+sale.id)).sale_type,"take_away");
  const queued=await f.patch(profile,{allowed_sale_types:["dine_in"]});
  assert.deepEqual(queued.config.allowed_sale_types,["dine_in","take_away"]);
  assert.deepEqual(queued.pending_config.allowed_sale_types,["dine_in"]);
  assert.deepEqual((await read(token,"/context")).allowed_sale_types.map(type=>type.code),["dine_in"]);
  await write(token,"/sales",{lines:[f.line],sale_type:"take_away"},400);
  const paid=await write(token,"/sales/"+sale.id+"/checkout",{revision:sale.revision,expected_total_minor:sale.total_minor,payments:[f.tender(sale.total_minor)]},200);
  assert.equal(paid.sale_type,"take_away");
  assert.deepEqual((await read(token,"/context")).allowed_sale_types.map(type=>type.code),["dine_in"]);
  await write(token,"/sales",{lines:[f.line],sale_type:"take_away"},400);
  assert.equal((await write(token,"/sales",{lines:[f.line]})).sale_type,"dine_in");
  const reversal=await write(token,"/sales/"+paid.id+"/reverse",{reason:"Keep the historical sale type"});
  assert.equal(reversal.sale_type,"take_away");
});

test("POS reload applies sale choices and delivery defaults while a cashier shift is open", async () => {
  const f=await saleTypeFixture("sale-choice-staging");
  const profile=await f.profile("Staged choices",{cashier_shift_enabled:true,default_sale_type:"pickup",
    allowed_sale_types:["pickup","delivery"]});
  const token=await start(profile,f.discovery);
  const shift=await write(token,"/cashier-shifts",{});
  const queued=await f.patch(profile,{allowed_sale_types:["dine_in"],default_sale_type:"dine_in",default_delivery_company:null});
  assert.equal(queued.config.default_sale_type,"pickup");
  assert.equal(queued.pending_config.default_sale_type,"dine_in");
  const response=await request(prefix+"/context",token);
  assert.equal(response.headers.get("cache-control"),"private, no-store");
  const current=await status(response,200);
  assert.equal(current.cashier_shift.id,shift.id);
  assert.equal(current.profile.config.default_sale_type,"dine_in");
  assert.deepEqual(current.profile.config.allowed_sale_types,["dine_in"]);
  assert.deepEqual(current.allowed_sale_types.map(type=>type.code),["dine_in"]);
  assert.equal(current.profile.config.default_delivery_company,null);
  const listed=await listedProfile(profile.id,f.discovery);
  assert.equal(listed.config.default_sale_type,"dine_in");
  assert.equal(listed.config.default_delivery_company,null);
  const sale=await write(token,"/sales",{lines:[f.line]});
  assert.equal(sale.sale_type,"dine_in");
  await write(token,"/sales/"+sale.id+"/cancel",{revision:sale.revision,reason:"Test"},200);
  await closeShift(token,shift,await reconciliation(token,shift));
  const promoted=await read(token,"/context");
  assert.equal(promoted.profile.config.default_sale_type,"dine_in");
  assert.deepEqual(promoted.allowed_sale_types.map(type=>type.code),["dine_in"]);
  assert.equal(promoted.profile.config.default_delivery_company,null);
  assert.equal((await adminWrite("/profiles/"+profile.id,"GET",undefined,200,f.token)).pending_config,null);
});

test("profile allowed sale types follow enabled business types and include future types only in all mode",async()=>{
  const f=await saleTypeFixture("allowed-types-business");
  const all=await f.profile("All enabled"),custom=await f.profile("Pickup only",{allowed_sale_types:["pickup"],default_sale_type:"pickup"});
  const allToken=await start(all,f.discovery),customToken=await start(custom,f.discovery);
  let master=await f.manage();
  master=await f.manage("PUT",{revision:master.revision,sale_types:[...master.sale_types,{code:"drive_through",name:"Drive through",enabled:true,sort_order:4}]});
  assert.ok((await read(allToken,"/context")).allowed_sale_types.some(type=>type.code==="drive_through"));
  assert.deepEqual((await read(customToken,"/context")).allowed_sale_types.map(type=>type.code),["pickup"]);
  await write(customToken,"/sales",{lines:[f.line],sale_type:"drive_through"},400);
  let saved=await f.patch(custom,{allowed_sale_types:["pickup","drive_through"]});
  assert.equal((await read(customToken,"/context")).allowed_sale_types.length,2);
  master=await f.manage("PUT",{revision:master.revision,sale_types:master.sale_types.map(type=>({...type,enabled:type.code!=="drive_through",name:type.code==="pickup"?"Collect at counter":type.name}))});
  const choices=(await read(customToken,"/context")).allowed_sale_types;
  assert.deepEqual(choices.map(type=>[type.code,type.name]),[["pickup","Collect at counter"]]);
  // A retained disabled selection does not prevent editing unrelated profile settings.
  saved=await f.patch(saved,{prompt_guest_cover:true});assert.deepEqual(saved.config.allowed_sale_types,["pickup","drive_through"]);
  await write(customToken,"/sales",{lines:[f.line],sale_type:"drive_through"},400);
  await f.patch(saved,{allowed_sale_types:["drive_through"],default_sale_type:"drive_through"},400);
  await f.manage("PUT",{revision:master.revision,sale_types:master.sale_types.map(type=>({...type,enabled:type.code!=="pickup"}))},409);
});


test("document series save fixed prefixes with every reset mode and avoid duplicate numbers across periods",async()=>{
  const f=await seriesFixture("series-fixed-prefix");
  for(const reset of ["daily","monthly","yearly","continues"]) {
    const created=await f.create({name:reset,template:reset.toUpperCase()+"-",reset,digits:4});
    assert.equal(created.template,reset.toUpperCase()+"-");assert.equal(created.reset,reset);
    const edited=await f.manage("/"+created.id,"PATCH",{revision:created.revision,template:"FIXED-"+reset.toUpperCase()+"-",reset,digits:4});
    assert.equal(edited.template,"FIXED-"+reset.toUpperCase()+"-");assert.match(edited.next_number,/-0001$/);
  }
  const old=await f.create({name:"Sale from screenshot",template:"INV-{YYYYMM}-",reset:"monthly",digits:6,current:1024});
  const series=await f.manage("/"+old.id,"PATCH",{revision:old.revision,template:"INV-",reset:"monthly",digits:4});
  assert.equal(series.template,"INV-");assert.equal(series.reset,"monthly");assert.equal(series.digits,4);
  assert.equal(series.next_number,"INV-1025");
  const profile=await f.profile("Fixed invoice prefix",{sale_series_id:series.id}),token=await start(profile,f.discovery);
  const bill=await write(token,"/sales",{lines:[f.line]});
  const paid=await write(token,`/sales/${bill.id}/checkout`,{revision:bill.revision,expected_total_minor:bill.total_minor,payments:[f.tender(bill.total_minor)]},200);
  assert.equal(paid.document_number,"INV-1025");
  const context=await read(token,"/context"),date=context.local_date;
  const month=new Date(Date.parse(date.slice(0,7)+"-01T12:00:00Z"));month.setUTCMonth(month.getUTCMonth()+1);
  const future=month.toISOString().slice(0,10);
  const reserve=async business_date=>(await write(token,"/document-number-ranges",{kind:"sale",business_date,request_id:randomUUID(),revision:context.document_numbering.revision},200)).range;
  const next=await reserve(future);assert.equal(next.prefix,"INV-");assert.equal(next.first_value,1026);
  const back=await reserve(date);assert.equal(back.first_value,next.last_value+1);
  const current=await f.get(series.id);assert.equal(current.minimum_current,0);assert.equal(current.previous_highest,back.last_value);
  const reset=await f.manage("/"+series.id+"/reset","POST",{revision:current.revision,expected_current:current.current,current:0});
  assert.equal(reset.next_number,"INV-0001");assert.equal(reset.allow_duplicate_numbers,true);assert.match(reset.warning,/duplicate/);
  assert.equal((await read(token,"/sales/"+paid.id)).document_number,"INV-1025");
});


test("manual resets warn but permit duplicate sale numbers without replacing records or reserved ranges",async()=>{
  const f=await seriesFixture("series-repeat-sale"),series=await f.create({template:"INV-",reset:"continues"});
  const profile=await f.profile("Reset invoice",{sale_series_id:series.id}),token=await start(profile,f.discovery);
  const reserve=async()=>{const context=await read(token,"/context");return (await write(token,"/document-number-ranges",{
    kind:"sale",business_date:context.local_date,request_id:randomUUID(),revision:context.document_numbering.revision},200)).range;};
  const oldRange=await reserve(),unusedRange=await reserve();
  assert.equal(oldRange.first_value,1);assert.equal(unusedRange.last_value,512);
  const pay=async claim=>{const bill=await write(token,"/sales",{lines:[f.line]});return write(token,`/sales/${bill.id}/checkout`,{
    revision:bill.revision,expected_total_minor:bill.total_minor,payments:[f.tender(bill.total_minor)],...(claim?{document_claim:claim}:{})},200);};
  const original=await pay({range_id:oldRange.id,ordinal:1}),second=await pay({range_id:oldRange.id,ordinal:2});
  assert.equal(original.document_number,"INV-0001");assert.equal(second.document_number,"INV-0002");
  const row=await f.get(series.id);assert.equal(row.current,512);assert.equal(row.previous_highest,512);assert.equal(row.minimum_current,0);
  const reset=await f.manage("/"+series.id+"/reset","POST",{revision:row.revision,expected_current:512,current:1});
  assert.equal(reset.current,1);assert.equal(reset.next_number,"INV-0002");assert.equal(reset.allow_duplicate_numbers,true);assert.match(reset.warning,/duplicate/);
  const context=await read(token,"/context");assert.equal(context.document_numbering.series.sale.allow_duplicate_numbers,true);
  const bill=await write(token,"/sales",{lines:[f.line]}),key=randomUUID();
  const body={revision:bill.revision,expected_total_minor:bill.total_minor,payments:[f.tender(bill.total_minor)]};
  const repeated=await write(token,`/sales/${bill.id}/checkout`,body,200,key);
  assert.equal(repeated.document_number,second.document_number);assert.notEqual(repeated.id,second.id);
  assert.deepEqual(await write(token,`/sales/${bill.id}/checkout`,body,200,key),repeated);
  assert.equal((await f.get(series.id)).current,2);
  for(const sale of [original,second,repeated])assert.equal((await read(token,"/sales/"+sale.id)).document_number,sale.document_number);
  const duplicates=(await prepare("SELECT id FROM sales WHERE business_id=? AND document_number='INV-0002'",f.business).all()).results;
  assert.deepEqual(duplicates.map(sale=>sale.id).sort(),[second.id,repeated.id].sort());
  const later=await pay({range_id:unusedRange.id,ordinal:257});assert.equal(later.document_number,"INV-0257");
  const ranges=await Promise.all([reserve(),reserve()]);
  assert.deepEqual(ranges.map(range=>range.first_value).sort((a,b)=>a-b),[3,259]);
  assert.ok(ranges.every(range=>range.series_epoch===reset.counter_epoch));
  assert.equal(ranges[0].series_id,series.id);
  await f.manage("/"+series.id+"/reset","POST",{revision:reset.revision,expected_current:1,current:0},409);
  const latest=await f.get(series.id);assert.equal(latest.current,514);assert.equal(latest.previous_highest,514);
  const resumed=await f.manage("/"+series.id+"/reset","POST",{revision:latest.revision,expected_current:514,current:1000});
  assert.equal(resumed.allow_duplicate_numbers,false);assert.equal(resumed.warning,undefined);
  assert.equal((await pay()).document_number,"INV-1001");
  const foreign=await seriesFixture("series-repeat-foreign");
  await f.manage("/"+series.id+"/reset","POST",{revision:resumed.revision,expected_current:1001,current:0},404,foreign.token);
  for(const current of [-1,1.5,"1",1000000000000])await f.manage("/"+series.id+"/reset","POST",{
    revision:resumed.revision,expected_current:1001,current},400);
});

test("manual reset permits repeated working-day and cashier-shift labels while keeping separate resource IDs",async()=>{
  const f=await seriesFixture("series-repeat-shift"),profile=await f.profile("Repeat day and shift",{
    working_day_enabled:true,cashier_shift_enabled:true}),token=await start(profile,f.discovery);
  const day=await write(token,"/working-days",{}),shift=await write(token,"/cashier-shifts",{working_day_id:day.id,opening_floats:[]});
  await closeShift(token,shift,await reconciliation(token,shift));
  await write(token,`/working-days/${day.id}/close`,{},200);
  for(const id of [profile.config.working_day_series_id,profile.config.cashier_shift_series_id]){
    const row=await f.get(id);assert.equal(row.current,1);
    const reset=await f.manage("/"+id+"/reset","POST",{revision:row.revision,expected_current:1,current:0});
    assert.equal(reset.current,0);assert.equal(reset.allow_duplicate_numbers,true);assert.match(reset.warning,/duplicate/);
  }
  const nextDay=await write(token,"/working-days",{}),nextShift=await write(token,"/cashier-shifts",{working_day_id:nextDay.id,opening_floats:[]});
  assert.equal(nextDay.document_number,day.document_number);assert.notEqual(nextDay.id,day.id);
  assert.equal(nextShift.document_number,shift.document_number);assert.notEqual(nextShift.id,shift.id);
  for(const [table,number] of [["working_days",day.document_number],["cashier_shifts",shift.document_number]]){
    assert.equal(await prepare(`SELECT count(*) AS count FROM ${table} WHERE business_id=? AND document_number=?`,f.business,number).first("count"),2);
  }
});


async function deliveryFixture(name){
  const f=await saleTypeFixture(name);
  const directory=(path="",method="GET",body,expected=200,token=f.token)=>adminWrite("/delivery-companies"+path,method,body,expected,token);
  const create=async(name,extra={},expected=201)=>{const current=await directory();return directory("","POST",{revision:current.revision,name,...extra},expected);};
  const edit=async(id,extra={},expected=200)=>{const current=await directory();return directory("/"+id,"PATCH",{revision:current.revision,...extra},expected);};
  const remove=async(id,expected=200)=>{const current=await directory();return directory("/"+id,"DELETE",{revision:current.revision},expected);};
  return {...f,directory,create,edit,remove};
}

test("delivery company JSON CRUD preserves business settings and validates owned image logos, revisions and access",async()=>{
  const f=await deliveryFixture("delivery-directory"),foreign=await deliveryFixture("delivery-directory-foreign");
  await prepare("UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.future_delivery_setting',17) WHERE id=?",f.business).run();
  const initial=await f.directory(),saleTypes=(await f.manage()).sale_types;
  const logo=f.business+"-logo",foreignLogo=foreign.business+"-logo";
  for(const [id,business,mime] of [[logo,f.business,"image/png"],[foreignLogo,foreign.business,"image/png"],["delivery-not-image",f.business,"application/pdf"]])
    await prepare("INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES (?,?,?,?,?,10)",id,business,id,"logo",mime).run();
  let created=await f.create("Fast Delivery",{logo_media_id:logo});const company=created.delivery_company;
  assert.equal(company.name,"Fast Delivery");assert.equal(company.enabled,true);assert.equal(company.logo_media_id,logo);assert.ok(company.logo_url.endsWith("/media/"+logo));
  assert.equal((await f.directory("/"+company.id)).delivery_company.id,company.id);
  await f.directory("/"+company.id,"PATCH",{revision:initial.revision,name:"Stale"},409);
  await f.create(" FAST Delivery ",{},400);
  for(const extra of [{name:" "},{enabled:"yes"},{logo_media_id:foreignLogo},{logo_media_id:"delivery-not-image"},{logo_media_id:"not-uploaded"},{business_id:foreign.business}])await f.create("Invalid",extra,400);
  created=await f.edit(company.id,{name:"Fast Delivery Cambodia",logo_media_id:null,enabled:false});
  assert.equal(created.delivery_company.logo_url,null);assert.equal(created.delivery_company.enabled,false);
  assert.equal((await f.options()).delivery_companies.find(row=>row.id===company.id).name,"Fast Delivery Cambodia");
  await f.directory("/"+company.id,"GET",undefined,404,foreign.token);
  await f.directory("/"+company.id,"PATCH",{revision:created.revision,name:"Foreign"},404,foreign.token);
  await f.directory("/"+company.id,"DELETE",{revision:created.revision},404,foreign.token);
  assert.equal((await f.remove(company.id)).deleted,true);await f.directory("/"+company.id,"GET",undefined,404);
  assert.deepEqual((await f.manage()).sale_types,saleTypes);
  assert.equal(JSON.parse(await prepare("SELECT selling_settings_json FROM businesses WHERE id=?",f.business).first("selling_settings_json")).future_delivery_setting,17);
  await f.directory("","GET",undefined,401,null);await f.directory("","GET",undefined,401,f.discovery);
  const staff=f.business+"-editor";await account(staff,f.business,"editor");
  const staffToken=(await status(await request("/api/auth/login",null,"POST",{email:emailFor(staff),passwordProof:proofFor(emailFor(staff)),authVersion:version}),200)).token;
  await f.directory("","GET",undefined,403,staffToken);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"deliveryCompanies\"]' WHERE id=?",f.business).run();
  await f.directory("","GET",undefined,403);await f.directory("","POST",{revision:initial.revision,name:"No access"},403);
});

test("table-required registers submit and close off-premise sales without a table", async () => {
  const f = await deliveryFixture("off-premise-orders");
  const types = await f.manage();
  await f.manage("PUT", { revision: types.revision, sale_types: types.sale_types.map(
    type => ({ ...type, require_table: type.code === "dine_in" }),
  ) });
  const profile = await f.profile("Mixed register", { table_mode: "required", default_delivery_company: null });
  const token = await start(profile, f.discovery);
  await write(token, "/sales", { lines: [f.line], sale_type: "dine_in" }, 400);
  await write(token, "/sales", { lines: [f.line], sale_type: "delivery" }, 400);
  for (const type of ["pickup", "take_away", "delivery"]) {
    let sale = await write(token, "/sales", {
      lines: [f.line], sale_type: type,
      ...(type === "delivery" ? { delivery_company: f.deliveryCompany.id } : {}),
    });
    sale = await write(token, "/sales/" + sale.id + "/submit", { revision: sale.revision }, 200);
    assert.equal(sale.table_id, null);
    const payment = { revision: sale.revision, expected_total_minor: sale.total_minor, payments: [f.tender(sale.total_minor)] };
    await write(token, "/sales/" + sale.id + "/checkout", { ...payment, sale_type: "dine_in" }, 400);
    const paid = await write(token, "/sales/" + sale.id + "/checkout", payment, 200);
    assert.equal(paid.sale_type, type);
  }
});

test("delivery sale validation uses the profile default and preserves, clears and locks the chosen company correctly",async()=>{
  const f=await deliveryFixture("delivery-sales"),foreign=await deliveryFixture("delivery-sales-foreign");
  const company=f.deliveryCompany,second=(await f.create("Second company")).delivery_company;
  const profile=await f.profile("Explicit company",{default_delivery_company:null}),token=await start(profile,f.discovery);
  assert.equal((await read(token,"/context")).profile.config.default_delivery_company,null);
  for(const delivery_company of [undefined,null,"",foreign.deliveryCompany.id,"missing-company",123])await write(token,"/sales",{
    lines:[f.line],sale_type:"delivery",...(delivery_company===undefined?{}:{delivery_company})},400);
  await write(token,"/sales/"+randomUUID()+"/submit",{lines:[f.line],sale_type:"delivery"},400);
  let sale=await write(token,"/sales",{lines:[f.line],sale_type:"delivery",delivery_company:company.id});
  assert.equal(sale.delivery_company,company.id);assert.equal(sale.delivery_company_name,company.name);
  sale=await write(token,"/sales/"+sale.id,{revision:sale.revision,note:"Keep delivery"},200,randomUUID(),"PATCH");
  assert.equal(sale.delivery_company,company.id);
  sale=await write(token,"/sales/"+sale.id,{revision:sale.revision,sale_type:"dine_in"},200,randomUUID(),"PATCH");
  assert.equal(sale.delivery_company,null);
  await write(token,"/sales/"+sale.id,{revision:sale.revision,sale_type:"delivery"},400,randomUUID(),"PATCH");
  sale=await write(token,"/sales/"+sale.id,{revision:sale.revision,sale_type:"delivery",delivery_company:company.id},200,randomUUID(),"PATCH");
  sale=await write(token,"/sales/"+sale.id+"/submit",{revision:sale.revision},200);
  sale=await write(token,"/sales/"+sale.id+"/request-bill",{revision:sale.revision},200);
  const checkout={revision:sale.revision,expected_total_minor:sale.total_minor,payments:[f.tender(sale.total_minor)]};
  await write(token,"/sales/"+sale.id+"/checkout",{...checkout,delivery_company:second.id},409);
  const paid=await write(token,"/sales/"+sale.id+"/checkout",checkout,200);assert.equal(paid.delivery_company,company.id);
  const list=await adminWrite("/sales","GET",undefined,200,f.token);assert.equal(list.sales.find(row=>row.id===sale.id).delivery_company_name,company.name);
  const regular=await write(token,"/sales",{lines:[f.line]});
  const convert={revision:regular.revision,sale_type:"delivery",expected_total_minor:regular.total_minor,payments:[f.tender(regular.total_minor)]};
  await write(token,"/sales/"+regular.id+"/checkout",convert,400);
  assert.equal((await write(token,"/sales/"+regular.id+"/checkout",{...convert,delivery_company:second.id},200)).delivery_company,second.id);
  const defaults=await f.profile("Default delivery",{default_sale_type:"delivery",default_delivery_company:second.id}),defaultToken=await start(defaults,f.discovery);
  const context=await read(defaultToken,"/context");assert.equal(context.business.delivery_companies.length,2);assert.equal(context.delivery_companies.length,2);
  assert.equal((await write(defaultToken,"/sales",{lines:[f.line]})).delivery_company,second.id);
  await f.patch(profile,{default_delivery_company:foreign.deliveryCompany.id},400);
  const {default_delivery_company:omitted,...legacyConfig}=defaults.config;
  const preserved=await adminWrite("/profiles/"+defaults.id,"PATCH",{config:legacyConfig},200,f.token);
  assert.equal((preserved.pending_config??preserved.config).default_delivery_company,second.id);
  await f.edit(second.id,{enabled:false},409);await f.remove(second.id,409);
  const pendingOnly=(await f.create("Pending delivery company")).delivery_company;
  const pending=await f.patch(defaults,{default_delivery_company:pendingOnly.id});
  assert.equal(pending.config.default_delivery_company,second.id);assert.equal(pending.pending_config.default_delivery_company,pendingOnly.id);
  await f.edit(pendingOnly.id,{enabled:false},409);await f.remove(pendingOnly.id,409);

});

test("delivery companies on existing sales survive retirement, splits and reversals and cannot be deleted",async()=>{
  const f=await deliveryFixture("delivery-history"),company=f.deliveryCompany;
  const profile=await f.profile("Delivery history",{default_delivery_company:null}),token=await start(profile,f.discovery);
  const id=randomUUID(),other=randomUUID();
  const submitted=await write(token,"/sales/"+id+"/submit",{lines:[{...f.line,quantity:2}],sale_type:"delivery",delivery_company:company.id});
  await write(token,"/sales/"+id+"/split",{expected_total_minor:submitted.total_minor,line_keys:submitted.lines.map(line=>line.line_key),parts:[
    {id,quantities:[1000],total_minor:200},{id:other,quantities:[1000],total_minor:200}]},200);
  for(const saleId of [id,other])assert.equal((await read(token,"/sales/"+saleId)).delivery_company,company.id);
  await f.edit(company.id,{name:"Renamed delivery",enabled:false});await f.remove(company.id,409);
  await write(token,"/sales",{lines:[f.line],sale_type:"delivery",delivery_company:company.id},400);
  await f.patch(profile,{default_delivery_company:company.id},400);
  const context=await read(token,"/context");assert.equal(context.delivery_companies.length,0);assert.equal(context.business.delivery_companies[0].enabled,false);
  let sale=await read(token,"/sales/"+id);
  sale=await write(token,"/sales/"+id+"/checkout",{revision:sale.revision,expected_total_minor:sale.total_minor,payments:[f.tender(sale.total_minor)]},200);
  assert.equal(sale.delivery_company_name,"Renamed delivery");
  const reverse=await write(token,"/sales/"+id+"/reverse",{reason:"Keep delivery association"});
  assert.equal(reverse.delivery_company,company.id);assert.equal(reverse.delivery_company_name,"Renamed delivery");
  const legacy=await write(token,"/sales",{lines:[f.line]});
  await prepare("UPDATE sales SET sale_type='delivery' WHERE id=?",legacy.id).run();
  assert.equal((await read(token,"/sales/"+legacy.id)).delivery_company,null);
  await write(token,"/sales/"+legacy.id+"/checkout",{revision:legacy.revision,expected_total_minor:legacy.total_minor,payments:[f.tender(legacy.total_minor)]},400);
});

test("delivery offline imports require a known company, retain retired companies and remain idempotent",async()=>{
  const f=await deliveryFixture("delivery-offline"),foreign=await deliveryFixture("delivery-offline-foreign");
  const profile=await f.profile("Offline delivery",{default_delivery_company:null}),token=await start(profile,f.discovery);
  const key=generateKeyPairSync("ed25519").publicKey.export({format:"jwk"}).x;
  await write(token,"/devices",{device_id:randomUUID(),device_name:"Delivery import",public_key:Buffer.from(key,"base64url").toString("hex")});
  const {epoch}=await write(token,"/store-authority",{}),context=await read(token,"/context");
  const payload={currency:"USD",exchange_rate:"4000",tax_mode:"disabled",tax_rate_bps:0,table_mode:"disabled",customer_id:"walkin_"+f.business,customer_name:"Walk-in",
    expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null},
    lines:[{line_key:"import-line",product_id:f.product,product_name:"Coffee",price_list_id:"",quantity:1,unit_price_minor:200,subtotal_minor:200,discount_minor:0,tax_minor:0,total_minor:200}],
    total_minor:200,payment_types:context.payment_types,payments:[f.tender(200)],receipt:{business_name:f.business,template:{show_tax:false},copies:1},sale_type:"delivery"};
  const event=body=>({epoch,sequence:1,kind:"checkout",resource_id:randomUUID(),occurred_at:new Date().toISOString(),settings:{working_day_enabled:false,cashier_shift_enabled:false},payload:body});
  await write(token,"/store-operations",event(payload),400);
  await write(token,"/store-operations",event({...payload,delivery_company:foreign.deliveryCompany.id}),400);
  await f.edit(f.deliveryCompany.id,{enabled:false});
  const input=event({...payload,delivery_company:f.deliveryCompany.id}),command=randomUUID();
  const imported=await write(token,"/store-operations",input,201,command);assert.equal(imported.delivery_company,f.deliveryCompany.id);
  assert.deepEqual(await write(token,"/store-operations",input,201,command),imported);
  assert.equal((await read(token,"/store-authority")).authority.last_sequence,1);
});


const receiptLogoPng=Buffer.from("iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+jKZwAAAAASUVORK5CYII=","base64");
const receiptSettingsInput={template_id:"pos_receipt",paper_mm:80,header_font:"noto_khmer",heading:"Receipt",footer:"Thank you",request_bill_copies:1,close_sale_copies:1};
const receiptUpload=async(token,bytes=receiptLogoPng,kind="logo",code=201,mime="image/png")=>{
  const form=new FormData();form.set("kind",kind);form.set("file",new Blob([bytes],{type:mime}),"receipt.png");
  const serialized=new Request("http://localhost"+prefix+"/settings/pos-receipt/images",{method:"POST",body:form});
  return status(await runtime.dispatchFetch(serialized.url,{method:"POST",headers:{authorization:"Bearer "+token,"content-type":serialized.headers.get("content-type")},body:await serialized.arrayBuffer()}),code);
};
test("receipt images upload to server storage, deduplicate and save URL-only settings with tenant isolation",async()=>{
  const f=await saleTypeFixture("receipt-urls"),other=await saleTypeFixture("receipt-urls-other");
  const profile=await f.profile("Receipt URLs"),token=await start(profile,f.discovery),foreignProfile=await other.profile("Foreign receipt"),foreignToken=await start(foreignProfile,other.discovery);
  const image=await receiptUpload(token);assert.equal(image.width,1);assert.equal(image.height,1);
  assert.deepEqual(await receiptUpload(token),image);
  const foreign=await receiptUpload(foreignToken);assert.notEqual(foreign.id,image.id);
  const file=await runtime.dispatchFetch(image.url);assert.equal(file.status,200);assert.deepEqual(Buffer.from(await file.arrayBuffer()),receiptLogoPng);
  await receiptUpload(token,Buffer.from("invalid"),"logo",400);await receiptUpload(token,receiptLogoPng,"unknown",400);await receiptUpload(token,receiptLogoPng,"logo",400,"image/svg+xml");
  await receiptUpload(token,Buffer.alloc(193*1024),"logo",413);
  const largeEdge=Buffer.from(receiptLogoPng);largeEdge.writeUInt32BE(193,16);await receiptUpload(token,largeEdge,"logo",400);
  const put=(body,code=200)=>write(token,"/settings/pos-receipt",body,code,randomUUID(),"PUT");
  const saved=(await put({...receiptSettingsInput,logo_url:image.url,bank_qr_url:image.url,variants:[{...receiptSettingsInput,template_name:"Copy",logo_url:image.url}]})).pos_receipt;
  assert.equal(saved.logo_url,image.url);assert.equal(saved.bank_qr_url,image.url);assert.equal(saved.variants[0].logo_url,image.url);
  const stored=await prepare("SELECT config_json FROM pos_profiles WHERE id=?",profile.id).first("config_json");
  assert.ok(!stored.includes("logo_png"));assert.ok(!stored.includes(receiptLogoPng.toString("base64")));assert.equal(JSON.parse(stored).pos_receipt.logo_url,"/media/"+image.id);
  assert.equal((await read(token,"/settings/pos-receipt")).pos_receipt.logo_url,image.url);
  assert.equal((await read(token,"/context")).profile.config.pos_receipt.variants[0].logo_url,image.url);
  for(const logo_url of [foreign.url,"data:image/png;base64,"+receiptLogoPng.toString("base64"),"https://bad.example/logo.png","/media/missing"])
    await put({...receiptSettingsInput,logo_url},400);
  await put({...receiptSettingsInput,logo_url:image.url,logo_png:receiptLogoPng.toString("base64")},400);
  const clear=(await put({...receiptSettingsInput,logo_url:null})).pos_receipt;assert.equal(clear.logo_url,undefined);assert.equal(clear.bank_qr_url,image.url);
  assert.equal(await prepare("SELECT count(*) AS count FROM media WHERE business_id=? AND id LIKE 'rimg_%'",f.business).first("count"),1);
  const before=JSON.parse(await prepare("SELECT config_json FROM pos_profiles WHERE id=?",profile.id).first("config_json")).pos_receipt;
  await adminWrite("/profiles/"+profile.id,"PATCH",{config:{...profile.config,pos_receipt:{...receiptSettingsInput,logo_url:foreign.url}}},200,f.token);
  assert.deepEqual(JSON.parse(await prepare("SELECT config_json FROM pos_profiles WHERE id=?",profile.id).first("config_json")).pos_receipt,before);
});

test("receipt image migration converts active and pending variants while Admin profile responses stay small",async()=>{
  const f=await saleTypeFixture("receipt-image-migrate"),foreign=await saleTypeFixture("receipt-image-migrate-foreign");
  const profile=await f.profile("Embedded receipt"),token=await start(profile,f.discovery);
  const receipt={...receiptSettingsInput,logo_png:receiptLogoPng.toString("base64"),bank_qr_png:receiptLogoPng.toString("base64"),heading:"Preserve Khmer",variants_version:3,
    variants:[{...receiptSettingsInput,template_name:"Second",logo_png:receiptLogoPng.toString("base64")}]};
  const active={...profile.config,pos_receipt:receipt},pending={...active,default_sale_type:"delivery"};
  await prepare("UPDATE pos_profiles SET config_json=?,pending_config_json=? WHERE id=?",JSON.stringify(active),JSON.stringify(pending),profile.id).run();
  const list=await adminWrite("/profiles","GET",undefined,200,f.token);assert.ok(list.profiles.every(row=>row.config.pos_receipt===undefined&&row.pending_config?.pos_receipt===undefined));
  const adminProfile=await adminWrite("/profiles/"+profile.id,"GET",undefined,200,f.token);assert.equal(adminProfile.config.pos_receipt,undefined);assert.equal(adminProfile.pending_config.pos_receipt,undefined);
  const migrate="/profiles/"+profile.id+"/receipt-images/migrate";
  await adminWrite(migrate,"POST",{},404,foreign.token);
  assert.equal((await adminWrite(migrate,"POST",{},200,f.token)).migrated,true);
  assert.equal((await adminWrite(migrate,"POST",{},200,f.token)).migrated,false);
  const migrated=await prepare("SELECT config_json,pending_config_json FROM pos_profiles WHERE id=?",profile.id).first();
  for(const json of [migrated.config_json,migrated.pending_config_json]){
    assert.ok(!json.includes("logo_png"));assert.ok(!json.includes("bank_qr_png"));const settings=JSON.parse(json).pos_receipt;
    assert.equal(settings.logo_url,settings.bank_qr_url);assert.equal(settings.logo_url,settings.variants[0].logo_url);assert.equal(settings.variants_version,3);assert.equal(settings.heading,"Preserve Khmer");
  }
  const body={config:{...adminProfile.pending_config,default_delivery_company:f.deliveryCompany.id}};
  assert.ok(Buffer.byteLength(JSON.stringify(body))<8000);
  await adminWrite("/profiles/"+profile.id,"PATCH",body,200,f.token);
  assert.equal((await read(token,"/context")).profile.config.pos_receipt.heading,"Preserve Khmer");
  assert.equal((await write(token,"/settings/pos-receipt/migrate-images",{},200)).migrated,false);
  const badSaved={...profile.config,pos_receipt:{...receipt,logo_png:"broken"}};
  await prepare("UPDATE pos_profiles SET config_json=?,pending_config_json=NULL WHERE id=?",JSON.stringify(badSaved),profile.id).run();
  await adminWrite(migrate,"POST",{},400,f.token);
  assert.equal(await prepare("SELECT config_json FROM pos_profiles WHERE id=?",profile.id).first("config_json"),JSON.stringify(badSaved));
});


test("Label Printers only group by Quantity on create and edit and appear in the business printer API",async()=>{
  const f=await saleTypeFixture("label-printers"),foreign=await saleTypeFixture("label-printers-foreign");
  const directory=(path="",method="GET",body,expected=200,token=f.token)=>adminWrite("/printers"+path,method,body,expected,token);
  const label=await directory("","POST",{printer_name:"Packing labels",printer_type:"Label Printer"},201);
  assert.equal(label.printer_type,"Label Printer");assert.equal(label.group_item_by,"Quantity");
  const explicit=await directory("","POST",{printer_name:"Explicit label",printer_type:"Label Printer",group_item_by:"Quantity"},201);
  for(const group_item_by of ["None","Order","Line Item","",null,"quantity"]){
    await directory("","POST",{printer_name:"Invalid label",printer_type:"Label Printer",group_item_by},400);
    await directory("/"+label.id,"PATCH",{group_item_by},400);
  }
  const renamed=await directory("/"+label.id,"PATCH",{printer_name:"Box labels"});assert.equal(renamed.group_item_by,"Quantity");
  await directory("/"+label.id,"GET",undefined,404,foreign.token);
  await directory("/"+label.id,"PATCH",{printer_name:"Foreign"},404,foreign.token);
  const receipt=await directory("","POST",{printer_name:"Switching printer",printer_type:"Receipt Printer",group_item_by:"None"},201);
  const converted=await directory("/"+receipt.id,"PATCH",{printer_type:"Label Printer"});assert.equal(converted.group_item_by,"Quantity");
  assert.equal((await directory("/"+receipt.id,"PATCH",{printer_type:"Receipt Printer",group_item_by:"None"})).group_item_by,"None");
  const profile=await f.profile("Labels API"),token=await start(profile,f.discovery);
  const printer=(await read(token,"/printers")).printers.find(row=>row.id===label.id);
  assert.equal(printer.printer_type,"Label Printer");assert.equal(printer.group_item_by,"Quantity");
  assert.ok((await read(token,"/context")).printers.some(row=>row.id===explicit.id&&row.printer_type==="Label Printer"));
  for(const group of ["None","Order","Line Item"])
    await assert.rejects(prepare("UPDATE printers SET group_item_by=? WHERE id=?",group,label.id).run(),/CHECK constraint failed/);
  await directory("/"+label.id+"/products","POST",{product_ids:[f.product]});
  const catalog=(await read(token,"/catalog")).products.find(row=>row.id===f.product);
  assert.deepEqual(catalog.label_printers.map(row=>row.id),[label.id]);
  assert.equal(catalog.allow_send_to_kitchen,false);
  await directory("/"+explicit.id,"DELETE");await directory("/"+explicit.id,"GET",undefined,404);
});


test("Label Printer assignment round trips through product editing without clearing separate kitchen routing",async()=>{
  const f=await saleTypeFixture("label-editor-routing"),foreign=await saleTypeFixture("label-editor-foreign");
  const create=(name,type)=>adminWrite("/printers","POST",{printer_name:name,printer_type:type},201,f.token);
  const label=await create("Box labels","Label Printer"),kot=await create("Kitchen ticket","KOT Printer"),receipt=await create("Till","Receipt Printer");
  const foreignLabel=await adminWrite("/printers","POST",{printer_name:"Other labels",printer_type:"Label Printer"},201,foreign.token);
  const detail=async()=> (await status(await request("/api/admin/catalog?productId="+f.product,f.token),200)).products[0];
  const productCategory=await prepare("SELECT category_id FROM products WHERE id=?",f.product).first("category_id");
  const put=async(body,code=200)=>status(await request("/api/admin/products/"+f.product,f.token,"PUT",{nameKm:"Label product",categoryId:productCategory,priceCents:2,...body}),code);
  const choices=await status(await request("/api/admin/products/printer-options",f.token),200);
  assert.ok(choices.printers.some(row=>row.id===label.id&&row.printer_type==="Label Printer"));
  assert.ok(!choices.printers.some(row=>row.id===receipt.id||row.id===foreignLabel.id));
  await put({allowSendToKitchen:true,printerIds:[kot.id],labelPrinterIds:[label.id,label.id]});
  assert.deepEqual((await detail()).printerIds,[kot.id]);assert.deepEqual((await detail()).labelPrinterIds,[label.id]);
  assert.equal(await prepare("SELECT count(*) AS count FROM product_printers WHERE business_id=? AND product_id=?",f.business,f.product).first("count"),2);
  await put({nameEn:"Preserve routes"});assert.deepEqual((await detail()).labelPrinterIds,[label.id]);
  await put({allowSendToKitchen:false});assert.deepEqual((await detail()).labelPrinterIds,[label.id]);assert.deepEqual((await detail()).printerIds,[]);
  for(const labelPrinterIds of [[foreignLabel.id],[kot.id],[receipt.id],null,[123]])await put({labelPrinterIds},400);
  const profile=await f.profile("Label routing"),token=await start(profile,f.discovery);
  const catalog=(await read(token,"/catalog")).products.find(row=>row.id===f.product);
  assert.equal(catalog.allow_send_to_kitchen,false);assert.deepEqual(catalog.printers,[]);assert.deepEqual(catalog.label_printers.map(row=>row.id),[label.id]);
  const bulk="/printers/"+label.id+"/products",category=await prepare("SELECT category_id FROM products WHERE id=?",f.product).first("category_id");
  const assigned=await adminWrite(bulk,"POST",{product_ids:[f.product],category_ids:[category]},200,f.token);assert.equal(assigned.added,0);assert.equal(assigned.already_assigned,1);
  assert.equal((await adminWrite(bulk,"GET",undefined,200,f.token)).products.find(row=>row.id===f.product).assigned,true);
  await adminWrite(bulk,"POST",{product_ids:[foreign.product]},400,f.token);await adminWrite(bulk,"GET",undefined,404,foreign.token);
  await put({allowSendToKitchen:true,printerIds:[kot.id]});await put({labelPrinterIds:[]});
  assert.deepEqual((await detail()).labelPrinterIds,[]);assert.deepEqual((await detail()).printerIds,[kot.id]);
  const created=await status(await request("/api/admin/products",f.token,"POST",{revenueGroup:"general",nameKm:"New labelled product",categoryId:productCategory,priceCents:2,labelPrinterIds:[label.id,label.id]}),201);
  const fresh=(await status(await request("/api/admin/catalog?productId="+created.id,f.token),200)).products[0];
  assert.deepEqual(fresh.labelPrinterIds,[label.id]);assert.deepEqual(fresh.printerIds,[]);assert.equal(Boolean(fresh.allowSendToKitchen),false);

});

async function revenueFixture(name) {
  const f=await saleTypeFixture(name);
  const directory=(path="",method="GET",body,expected=200,token=f.token)=>adminWrite("/revenue-groups"+path,method,body,expected,token);
  const create=async(name,extra={},expected=201)=>directory("","POST",{revision:(await directory()).revision,name,...extra},expected);
  const edit=async(id,changes,expected=200)=>directory("/"+id,"PATCH",{revision:(await directory()).revision,...changes},expected);
  const remove=async(id,expected=200)=>directory("/"+id,"DELETE",{revision:(await directory()).revision},expected);
  return {...f,directory,create,edit,remove};
}

test("revenue groups CRUD uses tenant business JSON with revision, access and reference protection",async()=>{
  const f=await revenueFixture("revenue-directory"),foreign=await revenueFixture("revenue-foreign");
  await prepare("UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.future_setting',42) WHERE id=?",f.business).run();
  const initial=await f.directory();assert.deepEqual(initial.revenue_groups,[{id:"general",name:"General",enabled:true}]);
  const food=(await f.create("Food")).revenue_group;
  assert.equal((await f.directory("/"+food.id)).revenue_group.name,"Food");
  await f.directory("/"+food.id,"PATCH",{revision:initial.revision,name:"Stale"},409);
  await f.create(" FOOD ",{},400);
  for(const input of [{name:" "},{enabled:null},{enabled:"yes"},{business_id:foreign.business}])await f.create("Invalid",input,400);
  for(const method of ["GET","PATCH","DELETE"])await f.directory("/"+food.id,method,method==="GET"?undefined:{revision:initial.revision,name:"Foreign"},404,foreign.token);
  await f.edit(food.id,{name:"Food sales",enabled:false});await f.remove("general",400);
  await f.edit(food.id,{enabled:true});await f.remove("general",409);
  assert.equal((await f.remove(food.id)).deleted,true);await f.directory("/"+food.id,"GET",undefined,404);
  const settings=JSON.parse(await prepare("SELECT selling_settings_json FROM businesses WHERE id=?",f.business).first("selling_settings_json"));
  assert.equal(settings.future_setting,42);assert.ok(settings.sale_types);assert.ok(settings.delivery_companies);
  await f.directory("","GET",undefined,401,null);
  const user=f.business+"-editor";await account(user,f.business,"editor");
  const staff=(await status(await request("/api/auth/login",null,"POST",{email:emailFor(user),passwordProof:proofFor(emailFor(user)),authVersion:version}),200)).token;
  await f.directory("","GET",undefined,403,staff);
  await status(await request("/api/admin/products/revenue-groups",staff),200);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"revenueGroups\"]' WHERE id=?",f.business).run();
  await f.directory("","GET",undefined,403);
});

test("category default revenue groups are optional, tenant isolated and reference protected",async()=>{
  const f=await revenueFixture("category-revenue-default"),foreign=await revenueFixture("category-revenue-foreign");
  const food=(await f.create("Food")).revenue_group,other=(await foreign.create("Foreign group")).revenue_group;
  const inactive=(await f.create("Retired",{enabled:false})).revenue_group;
  const api=async(path,method="GET",body,expected=200,token=f.token)=>status(await request("/api/admin/"+path,token,method,body),expected);
  const create=(body,expected=201)=>api("categories","POST",{nameKm:"Category",...body},expected);
  const blank=await create({});
  assert.equal(await prepare("SELECT default_revenue_group FROM categories WHERE id=?",blank.id).first("default_revenue_group"),null);
  const category=await create({default_revenue_group:food.id});
  const detail=async()=> (await api("catalog")).categories.find(row=>row.id===category.id);
  assert.equal((await detail()).defaultRevenueGroup,food.id);
  await api("categories/"+category.id,"PUT",{nameKm:"Renamed"});
  assert.equal((await detail()).defaultRevenueGroup,food.id,"Older category editors preserve the saved default");
  await f.remove(food.id,409);
  for(const value of [other.id,inactive.id,"missing",123,false,{}]) {
    await create({defaultRevenueGroup:value},400);
    await api("categories/"+category.id,"PUT",{nameKm:"Rejected",defaultRevenueGroup:value},400);
  }
  assert.equal((await detail()).defaultRevenueGroup,food.id);
  await api("categories/"+category.id,"PUT",{nameKm:"Foreign edit",defaultRevenueGroup:other.id},404,foreign.token);
  await assert.rejects(prepare("UPDATE categories SET default_revenue_group=? WHERE id=?",other.id,category.id).run(),/CATEGORY_DEFAULT_REVENUE_GROUP_CHANGED/);
  await assert.rejects(prepare("INSERT INTO categories(id,business_id,name,slug,default_revenue_group) VALUES (?,?,?,?,?)","foreign-category-default",foreign.business,"Foreign","foreign-default",food.id).run(),/CATEGORY_DEFAULT_REVENUE_GROUP_CHANGED/);
  await f.edit(food.id,{enabled:false});
  await api("categories/"+category.id,"PUT",{nameKm:"Keep inactive default",defaultRevenueGroup:food.id});
  assert.equal((await detail()).defaultRevenueGroup,food.id);
  await create({defaultRevenueGroup:food.id},400);
  await api("categories/"+category.id,"PUT",{nameKm:"Clear default",defaultRevenueGroup:""});
  assert.equal((await detail()).defaultRevenueGroup,null);
  await f.edit(food.id,{enabled:true});
  await api("categories/"+category.id,"PUT",{nameKm:"Set default",defaultRevenueGroup:food.id});
  await api("categories/"+category.id,"PUT",{nameKm:"Clear nullable",default_revenue_group:null});
  assert.equal((await detail()).defaultRevenueGroup,null);
  assert.equal((await f.remove(food.id)).deleted,true);
});

test("new products inherit category revenue groups only when an explicit group is not selected",async()=>{
  const f=await revenueFixture("product-category-revenue"),foreign=await revenueFixture("product-category-revenue-foreign");
  const food=(await f.create("Food")).revenue_group,drinks=(await f.create("Drinks")).revenue_group,other=(await foreign.create("Other")).revenue_group;
  const api=async(path,method="GET",body,expected=200)=>status(await request("/api/admin/"+path,f.token,method,body),expected);
  const category=await api("categories","POST",{nameKm:"Food category",defaultRevenueGroup:food.id},201);
  const body={nameKm:"Inherited product",categoryId:category.id,priceCents:2};
  const created=[];
  for(const option of [{},{revenueGroup:""},{revenueGroup:null},{revenue_group:"  "}]) {
    const product=await api("products","POST",{...body,...option},201);created.push(product);
    assert.equal(product.revenueGroup,food.id);
    assert.equal(await prepare("SELECT revenue_group FROM products WHERE id=?",product.id).first("revenue_group"),food.id);
  }
  const override=await api("products","POST",{...body,revenueGroup:drinks.id},201);
  assert.equal(override.revenueGroup,drinks.id);
  const snakeOverride=await api("products","POST",{...body,revenue_group:drinks.id},201);
  assert.equal(snakeOverride.revenueGroup,drinks.id);
  for(const revenueGroup of [other.id,"missing",false,123])await api("products","POST",{...body,revenueGroup},400);
  await f.edit(food.id,{enabled:false});
  await api("products","POST",body,400);
  assert.equal((await api("products","POST",{...body,revenueGroup:drinks.id},201)).revenueGroup,drinks.id);
  await f.edit(food.id,{enabled:true});
  await api("categories/"+category.id,"PUT",{nameKm:"New default",defaultRevenueGroup:drinks.id});
  assert.equal((await api("products","POST",body,201)).revenueGroup,drinks.id);
  await api("products/"+created[0].id,"PUT",{...body,nameKm:"Keep saved classification"});
  assert.equal(await prepare("SELECT revenue_group FROM products WHERE id=?",created[0].id).first("revenue_group"),food.id);
  const profile=await f.profile("Category inheritance sales"),token=await start(profile,f.discovery);
  const sale=await write(token,"/sales",{lines:[{product_id:created[0].id,quantity:1}]});
  assert.equal(sale.lines[0].revenue_group,food.id);
  await api("categories/"+category.id,"PUT",{nameKm:"No default",defaultRevenueGroup:null});
  await api("products","POST",body,400);
});

test("revenue group is required for new products and validates business, activity and catalog output",async()=>{
  const f=await revenueFixture("revenue-products"),foreign=await revenueFixture("revenue-products-foreign");
  const food=(await f.create("Food")).revenue_group,other=(await foreign.create("Other")).revenue_group;
  const categoryId=await prepare("SELECT category_id FROM products WHERE id=?",f.product).first("category_id");
  const body={nameKm:"Revenue product",categoryId,priceCents:2};
  for(const group of [undefined,null,"",123,other.id])await status(await request("/api/admin/products",f.token,"POST",{...body,revenueGroup:group}),400);
  const created=await status(await request("/api/admin/products",f.token,"POST",{...body,revenueGroup:food.id}),201);
  const detail=async()=> (await status(await request("/api/admin/catalog?productId="+created.id,f.token),200)).products[0];
  assert.equal((await detail()).revenueGroup,food.id);
  const profile=await f.profile("Revenue catalog"),token=await start(profile,f.discovery);
  assert.equal((await read(token,"/catalog")).products.find(product=>product.id===created.id).revenue_group,food.id);
  await f.edit(food.id,{enabled:false});
  await status(await request("/api/admin/products",f.token,"POST",{...body,revenueGroup:food.id}),400);
  await status(await request("/api/admin/products/"+created.id,f.token,"PUT",{...body,revenueGroup:food.id}),200);
  await status(await request("/api/admin/products/"+created.id,f.token,"PUT",{...body,nameKm:"Keep saved group"}),200);
  for(const revenueGroup of [null,other.id,"missing"])await status(await request("/api/admin/products/"+created.id,f.token,"PUT",{...body,revenueGroup}),400);
  assert.equal((await detail()).revenueGroup,food.id);await f.remove(food.id,409);
  const choices=await status(await request("/api/admin/products/revenue-groups",f.token),200);
  assert.equal(choices.revenue_groups.find(group=>group.id===food.id).enabled,false);assert.ok(!choices.revenue_groups.some(group=>group.id===other.id));
  await assert.rejects(prepare("UPDATE products SET revenue_group=? WHERE id=?",other.id,f.product).run(),/PRODUCT_REVENUE_GROUP_CHANGED/);
});

test("revenue group sale snapshots ignore clients and survive edits, splits and reversals",async()=>{
  const f=await revenueFixture("revenue-sales");
  const food=(await f.create("Food")).revenue_group,drinks=(await f.create("Drinks")).revenue_group;
  await prepare("UPDATE products SET revenue_group=? WHERE id=?",food.id,f.product).run();
  const profile=await f.profile("Revenue sales"),token=await start(profile,f.discovery);
  let sale=await write(token,"/sales",{lines:[{...f.line,line_key:"first",revenue_group:"spoof"}]});
  assert.equal(sale.lines[0].revenue_group,food.id);
  await prepare("UPDATE products SET revenue_group=? WHERE id=?",drinks.id,f.product).run();
  sale=await write(token,"/sales/"+sale.id,{revision:sale.revision,lines:[{...f.line,line_key:"first"},{...f.line,line_key:"second",revenue_group:food.id}]},200,randomUUID(),"PATCH");
  assert.deepEqual(sale.lines.map(line=>line.revenue_group),[food.id,drinks.id]);
  await f.remove(food.id,409);
  sale=await write(token,"/sales/"+sale.id+"/checkout",{revision:sale.revision,expected_total_minor:sale.total_minor,payments:[f.tender(sale.total_minor)]},200);
  assert.deepEqual(sale.lines.map(line=>line.revenue_group),[food.id,drinks.id]);
  const reversed=await write(token,"/sales/"+sale.id+"/reverse",{reason:"Revenue snapshot"});
  assert.deepEqual(reversed.lines.map(line=>line.revenue_group),[food.id,drinks.id]);
  const id=randomUUID(),other=randomUUID();
  const submitted=await write(token,"/sales/"+id+"/submit",{lines:[{...f.line,quantity:2}]});
  await prepare("UPDATE products SET revenue_group='general' WHERE id=?",f.product).run();
  await write(token,"/sales/"+id+"/split",{expected_total_minor:submitted.total_minor,line_keys:submitted.lines.map(line=>line.line_key),parts:[
    {id,quantities:[1000],total_minor:200},{id:other,quantities:[1000],total_minor:200}]},200);
  for(const saleId of [id,other])assert.equal((await read(token,"/sales/"+saleId)).lines[0].revenue_group,drinks.id);
});

test("revenue groups are assigned from tenant products during offline sale imports",async()=>{
  const f=await revenueFixture("revenue-offline"),group=(await f.create("Offline food")).revenue_group;
  await prepare("UPDATE products SET revenue_group=? WHERE id=?",group.id,f.product).run();
  const profile=await f.profile("Revenue offline"),token=await start(profile,f.discovery);
  const key=generateKeyPairSync("ed25519").publicKey.export({format:"jwk"}).x;
  await write(token,"/devices",{device_id:randomUUID(),device_name:"Revenue import",public_key:Buffer.from(key,"base64url").toString("hex")});
  const {epoch}=await write(token,"/store-authority",{}),context=await read(token,"/context");
  const payload={currency:"USD",exchange_rate:"4000",tax_mode:"disabled",tax_rate_bps:0,table_mode:"disabled",customer_id:"walkin_"+f.business,customer_name:"Walk-in",
    expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null},
    lines:[{line_key:"import-line",product_id:f.product,product_name:"Coffee",revenue_group:"spoof",price_list_id:"",quantity:1,unit_price_minor:200,subtotal_minor:200,discount_minor:0,tax_minor:0,total_minor:200}],
    total_minor:200,payment_types:context.payment_types,payments:[f.tender(200)],receipt:{business_name:f.business,template:{show_tax:false},copies:1}};
  const event={epoch,sequence:1,kind:"checkout",resource_id:randomUUID(),occurred_at:new Date().toISOString(),settings:{working_day_enabled:false,cashier_shift_enabled:false},payload};
  const saved=await write(token,"/store-operations",event);
  assert.equal(saved.lines[0].revenue_group,group.id);
  assert.equal((await read(token,"/sales/"+saved.id)).lines[0].revenue_group,group.id);
});

test("catalog revenue group filter combines search, category and status across pagination and matching IDs",async()=>{
  const f=await revenueFixture("revenue-catalog-filter"),foreign=await revenueFixture("revenue-filter-foreign");
  const food=(await f.create("Food")).revenue_group,drinks=(await f.create("Drinks")).revenue_group;
  const root=await prepare("SELECT category_id FROM products WHERE id=?",f.product).first("category_id"),child=f.business+"-child";
  await prepare("INSERT INTO categories(id,business_id,parent_id,name,slug) VALUES (?,?,?,'Child','child')",child,f.business,root).run();
  const products=[
    [f.business+"-food-a",root,"Food alpha",food.id,1],
    [f.business+"-food-b",child,"Food beta",food.id,0],
    [f.business+"-drink",root,"Drink",drinks.id,1],
  ];
  for(const [id,category,name,group,available] of products)await prepare(`INSERT INTO products
    (id,business_id,category_id,name,name_km,slug,price_cents,revenue_group,is_available)
    VALUES (?,?,?,?,?,?,2,?,?)`,id,f.business,category,name,name,id,group,available).run();
  async function requestCatalog(options,token){return request('/api/admin/catalog?'+new URLSearchParams(options),token);}
  const get=async(options={},token=f.token)=>status(await requestCatalog(options,token),200);
  const page=await get({revenueGroup:food.id,pageSize:'1',sortBy:'name-en'});
  assert.equal(page.pagination.total,2);assert.equal(page.products.length,1);
  assert.equal(page.products[0].id,products[0][0]);
  assert.equal((await get({revenueGroup:food.id,pageSize:'1',page:'2',sortBy:'name-en'})).products[0].id,products[1][0]);
  assert.ok(page.revenueGroups.some(group=>group.id===food.id));
  assert.equal((await get({revenueGroup:food.id,query:'beta',categoryId:root})).products[0].id,products[1][0]);
  assert.equal((await get({revenueGroup:food.id,categoryId:child,filter:'published'})).pagination.total,0);
  assert.deepEqual((await get({revenueGroup:food.id,filter:'published'})).products.map(row=>row.id),[products[0][0]]);
  assert.deepEqual((await get({revenueGroup:food.id,ids:'matches'})).productIds.toSorted(),products.slice(0,2).map(row=>row[0]).toSorted());
  assert.deepEqual((await get({revenueGroup:food.id,filter:'unpublished',ids:'matches'})).productIds,[products[1][0]]);
  await f.edit(food.id,{enabled:false});
  const retired=await get({revenueGroup:food.id});assert.equal(retired.pagination.total,2);
  assert.equal(retired.revenueGroups.find(group=>group.id===food.id).enabled,false);
  assert.equal((await get({revenueGroup:food.id},foreign.token)).pagination.total,0);
  assert.deepEqual((await get({revenueGroup:food.id,ids:'matches'},foreign.token)).productIds,[]);
  assert.equal((await get({revenueGroup:'missing'})).pagination.total,0);
  assert.equal((await get()).pagination.total,4);
});

test("large admin catalogs load bulk edit rows with images and prices and preserve product data on save",async()=>{
  const f=await revenueFixture("bulk-editor-large");
  const category=await prepare("SELECT category_id FROM products WHERE id=?",f.product).first("category_id");
  const products=Array.from({length:314},(_,index)=>({id:f.business+'-'+index,name:'Bulk product '+String(index).padStart(3,'0')}));
  await prepare(`INSERT INTO products(id,business_id,category_id,name,name_km,slug,price_cents,unit)
    SELECT json_extract(value,'$.id'),?,?,json_extract(value,'$.name'),json_extract(value,'$.name'),json_extract(value,'$.id'),2,'Unit'
    FROM json_each(?)`,f.business,category,JSON.stringify(products)).run();
  const first=products[0].id,last=products.at(-1).id;
  for(const id of [first,last])await db.batch([
    prepare("INSERT INTO media(id,business_id,object_key,filename,content_type,size_bytes) VALUES (?,?,?,'photo.png','image/png',10)",id+'-image',f.business,id+'-photo'),
    prepare("INSERT INTO product_images(product_id,media_id,business_id,sort_order,is_primary) VALUES (?,?,?,0,1)",id,id+'-image',f.business),
    prepare("INSERT INTO product_prices(business_id,price_list_id,product_id,target_key,price_amount) VALUES (?,?,?,'base',3)",f.business,f.business+'_normal',id),
  ]);
  const result=await status(await request('/api/admin/catalog?page=1&pageSize=1000',f.token),200);
  assert.equal(result.pagination.total,315);assert.equal(result.products.length,315);
  for(const id of [first,last]){
    const row=result.products.find(row=>row.id===id);assert.equal(row.images.length,1);assert.equal(row.images[0].id,id+'-image');
    assert.ok(result.priceEntries.some(row=>row.productId===id&&row.priceCents===3));
  }
  const changes=[first,last].map((id,index)=>({id,code:'BULK-'+index,nameKm:'Updated '+index,nameEn:'English '+index,nameZh:'',unit:'Glass'}));
  assert.equal((await status(await request('/api/admin/products/bulk-info',f.token,'PUT',{items:changes}),200)).updated,2);
  for(const item of changes){
    const saved=(await status(await request('/api/admin/catalog?productId='+item.id,f.token),200)).products[0];
    assert.equal(saved.nameKm,item.nameKm);assert.equal(saved.unit,'Glass');assert.equal(saved.code,item.code);
    assert.equal(saved.revenueGroup,'general');assert.equal(saved.images[0].id,item.id+'-image');
  }
  const page=await status(await request('/api/admin/catalog?page=2&pageSize=50',f.token),200);
  assert.equal(page.products.length,50);assert.equal(page.pagination.total,315);
});

async function voidPermissionFixture(name) {
  const f=await saleTypeFixture(name),profile=await f.profile('Void permissions'),owner=await start(profile,f.discovery);
  const pending=()=>write(owner,'/sales',{lines:[f.line]});
  const paid=async()=>{const sale=await pending();return write(owner,'/sales/'+sale.id+'/checkout',{
    revision:sale.revision,expected_total_minor:sale.total_minor,payments:[f.tender(sale.total_minor)],
  },200);};
  const operator=async(role)=>{
    const user=name+'-'+role;await account(user,f.business,role);
    await db.batch([
      prepare("UPDATE users SET permissions=? WHERE id=?",JSON.stringify({allow_void_bill:true,allow_edit_closed_bill:true}),user),
      prepare("INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES (?,?,?)",f.business,profile.id,user),
    ]);
    const token=await start(profile,await login(user,f.business));
    let permissions=(await read(token,'/context')).operator.permissions;
    const update=async(changes)=>{
      permissions={...permissions,...changes};
      return status(await request('/api/admin/users/'+user,f.token,'PATCH',{
        name:user,role,username:'',profile_ids:[profile.id],permissions,
      }),200);
    };
    return {user,token,update};
  };
  return {...f,profile,owner,pending,paid,operator};
}

test('void bill permissions separately authorize unclosed cancellation and paid reversal for staff and managers',async()=>{
  const f=await voidPermissionFixture('void-bill-permissions');
  const ownerFlags=(await read(f.owner,'/context')).operator.permissions;
  assert.equal(ownerFlags.allow_void_bill,true);assert.equal(ownerFlags.allow_void_closed_bill,true);
  for(const role of ['editor','manager']){
    const op=await f.operator(role),original=await f.paid();
    const flags=(await read(op.token,'/context')).operator.permissions;
    assert.equal(flags.allow_void_bill,true);assert.equal(flags.allow_void_closed_bill,false);
    const listed=(await status(await request('/api/admin/users',f.token),200)).users.find(user=>user.id===op.user);
    assert.equal(listed.permissions.allow_void_closed_bill,false);
    const unpaid=await f.pending();
    assert.equal((await write(op.token,'/sales/'+unpaid.id+'/cancel',{revision:unpaid.revision,reason:'Cancel unpaid'},200)).status,'cancelled');
    assert.equal((await write(op.token,'/sales/'+original.id+'/reverse',{reason:'Closed permission missing'},403)).code,'PERMISSION_DENIED');
    assert.equal(await prepare('SELECT count(*) AS count FROM sales WHERE reverses_sale_id=?',original.id).first('count'),0);
    await op.update({allow_void_bill:false,allow_void_closed_bill:true,allow_process_payment:false});
    const current=(await read(op.token,'/context')).operator.permissions;
    assert.equal(current.allow_void_bill,false);assert.equal(current.allow_void_closed_bill,true);
    const another=await f.pending();
    assert.equal((await write(op.token,'/sales/'+another.id+'/cancel',{revision:another.revision,reason:'Wrong permission'},403)).code,'PERMISSION_DENIED');
    const key=randomUUID(),body={reason:'Authorized closed bill reversal'};
    const reversed=await write(op.token,'/sales/'+original.id+'/reverse',body,201,key);
    assert.equal(reversed.reverses_sale_id,original.id);assert.equal(reversed.total_minor,-original.total_minor);
    assert.deepEqual(await write(op.token,'/sales/'+original.id+'/reverse',body,201,key),reversed);
    assert.equal((await read(f.owner,'/sales/'+original.id)).status,'paid');
    await op.update({allow_void_bill:true,allow_void_closed_bill:false});
    const later=await f.paid();
    await write(op.token,'/sales/'+later.id+'/reverse',{reason:'Permission revoked'},403);
    assert.equal((await write(op.token,'/sales/'+another.id+'/cancel',{revision:another.revision,reason:'Unclosed only'},200)).status,'cancelled');
  }
});

test('offline void commands enforce the separate permissions without advancing rejected operations',async()=>{
  const f=await voidPermissionFixture('void-bill-offline'),op=await f.operator('editor');
  const original=await f.paid(),later=await f.paid(),unpaid={id:randomUUID()};
  const device=randomUUID(),key=generateKeyPairSync('ed25519').publicKey.export({format:'jwk'}).x;
  const input={device_id:device,device_name:'Permission till',public_key:Buffer.from(key,'base64url').toString('hex')};
  await write(f.owner,'/devices',input);const {epoch}=await write(f.owner,'/store-authority',{});
  await write(op.token,'/devices',input);
  const context=await read(op.token,'/context');
  const event=(sequence,kind,resource_id,payload)=>({epoch,sequence,kind,resource_id,occurred_at:new Date().toISOString(),
    settings:{working_day_enabled:false,cashier_shift_enabled:false},payload});
  const reversal=(sequence,original)=>event(sequence,'reversal',randomUUID(),{original_sale_id:original.id,reason:'Offline reversal',
    expected_total_minor:original.total_minor,expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null}});
  const submit=event(1,'submit_sale',unpaid.id,{currency:'USD',exchange_rate:'4000',tax_mode:'disabled',tax_rate_bps:0,
    table_mode:'disabled',customer_id:'walkin_'+f.business,customer_name:'Walk-in',
    expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null},
    lines:[{line_key:'unpaid-line',product_id:f.product,product_name:'Coffee',price_list_id:'',quantity:1,
      unit_price_minor:200,subtotal_minor:200,discount_minor:0,tax_minor:0,total_minor:200}],
    total_minor:200,payment_types:context.payment_types,receipt:{business_name:f.business,template:{show_tax:false},copies:1}});
  await write(f.owner,'/store-operations',submit);
  await write(op.token,'/store-operations',reversal(2,original),403);
  assert.equal((await read(f.owner,'/store-authority')).authority.last_sequence,1);
  await op.update({allow_void_bill:false,allow_void_closed_bill:true});
  const saved=await write(op.token,'/store-operations',reversal(2,original));
  assert.equal(saved.reverses_sale_id,original.id);
  const cancel=event(3,'cancel_sale',unpaid.id,{reason:'Cancel unpaid'});
  await write(op.token,'/store-operations',cancel,403);
  assert.equal((await read(f.owner,'/store-authority')).authority.last_sequence,2);
  await op.update({allow_void_bill:true,allow_void_closed_bill:false});
  assert.equal((await write(op.token,'/store-operations',cancel,200)).status,'cancelled');
  await write(op.token,'/store-operations',reversal(4,later),403);
  assert.equal((await read(f.owner,'/store-authority')).authority.last_sequence,3);
});


test('native online orders include the working date and later dates before pagination', async () => {
  const token = await start(await newProfile('Online date range', {}));
  for (const [id, date, number, branch, table] of [
    ['range-before','2026-11-29','261129-701',main,'table-a'],
    ['range-same','2026-11-30','261130-702',main,'table-a'],
    ['range-after','2026-12-01','261201-703',main,'table-a'],
    ['range-foreign','2026-12-01','261201-704','other-branch','table-b'],
  ]) await prepare(`INSERT INTO orders(id,business_id,branch_id,table_id,posting_date,total_quantity,total_amount,currency,submission_id,submission_hash,order_number)
    VALUES (?,'cafe',?,?,?,1,1,'USD',?,?,?)`,id,branch,table,date,id,id,number).run();
  const query='/online-orders?posting_date_from=2026-11-30&page_size=1';
  const first=await read(token,query);
  assert.deepEqual(first.orders.map(row=>row.id),['range-after']);
  assert.equal(first.total_record,2);
  assert.equal(first.has_more,true);
  const second=await read(token,query+'&page=2');
  assert.deepEqual(second.orders.map(row=>row.id),['range-same']);
  assert.equal(second.has_more,false);
  const exact=await read(token,'/online-orders?posting_date=2026-11-30');
  assert.deepEqual(exact.orders.map(row=>row.id),['range-same']);
  await read(token,'/online-orders?posting_date_from=2026-02-30',400);
  const backlogPath = prefix + '/online-orders?status=submitted&posting_date_before=2026-11-30&include_total=0';
  const backlog = await request(backlogPath, token);
  assert.deepEqual((await backlog.json()).orders.filter(row=>row.id.startsWith('range-')).map(row=>row.id), ['range-before']);
  const headers = { 'if-none-match': backlog.headers.get('etag') };
  assert.equal((await request(backlogPath, token, 'GET', undefined, undefined, headers)).status, 304);
  assert.equal((await request(backlogPath + '&branch_id=other-branch', token, 'GET', undefined, undefined, headers)).status, 403);
  assert.equal((await request(backlogPath, null, 'GET', undefined, undefined, headers)).status, 401);
  await read(token,'/online-orders?posting_date_before=2026-02-30',400);
  // Keep this fixture separate from the subsequent exact-date review test.
  await prepare("DELETE FROM orders WHERE id IN ('range-before','range-same','range-after','range-foreign')").run();
});

test('native online orders use POS sessions and enforce branch scope and item decisions', async () => {
  const profile = await newProfile('Native online review', {});
  const token = await start(profile);
  for (const [id, branch, table, number] of [
    ['native-online-main', main, 'table-a', '261130-901'],
    ['native-online-other', 'other-branch', 'table-b', '261130-902'],
  ]) {
    await prepare(`INSERT INTO orders (id,business_id,branch_id,table_id,posting_date,total_quantity,total_amount,currency,submission_id,submission_hash,order_number)
      VALUES (?,'cafe',?,?,'2026-11-30',2,5.02,'USD',?,?,?)`, id,branch,table,id,id,number).run();
    for (const line of [1,2]) await prepare(`INSERT INTO order_products(order_id,line_number,product_id,quantity,price,price_list,total_amount)
      VALUES (?,?,'coffee',1,2.51,'normal',2.51)`,id,line).run();
  }
  await read(null, '/online-orders', 401);
  await read(discovery, '/online-orders', 403);
  const rows = await read(token, '/online-orders?posting_date=2026-11-30');
  assert.deepEqual(rows.orders.map(o=>o.id), ['native-online-main']);
  await read(token, '/online-orders?branch_id=other-branch', 403);
  await read(token, '/online-orders/native-online-other', 404);
  await write(token, '/online-orders/native-online-other', {status:'cancelled'},404,randomUUID(),'PATCH');
  const detail = await read(token, '/online-orders/native-online-main');
  assert.equal(detail.products.length,2);
  const products = detail.products.map((p,i)=>({id:p.id,status:i?'rejected':'accepted'}));
  await write(token, '/online-orders/native-online-main', {status:'accepted', products:products.slice(0,1)},400,randomUUID(),'PATCH');
  for (let i=0;i<2;i++) await write(token, '/online-orders/native-online-main', {status:'accepted', products},200,randomUUID(),'PATCH');
  assert.equal((await read(token, '/online-orders/native-online-main')).order.status,'accepted');
  assert.deepEqual((await read(token, '/online-orders/native-online-main')).products.map(p=>p.status),['accepted','rejected']);
  await write(token, '/online-orders/native-online-main', {status:'accepted',products:products.map(p=>({...p,status:'accepted'}))},409,randomUUID(),'PATCH');
  const reaccept = {status:'accepted', reaccept:true, products:products.map(p=>({...p,status:'accepted'}))};
  await write(token, '/online-orders/native-online-main', {...reaccept,products:[{...products[0],status:'rejected'},{...products[1],status:'accepted'}]},409,randomUUID(),'PATCH');
  for(let i=0;i<2;i++) await write(token, '/online-orders/native-online-main', reaccept,200,randomUUID(),'PATCH');
  assert.deepEqual((await read(token, '/online-orders/native-online-main')).products.map(p=>p.status),['accepted','accepted']);
  await write(token, '/online-orders/native-online-main', {status:'accepted',reaccept:true,products},409,randomUUID(),'PATCH');
  await write(token, '/online-orders/native-online-main', {status:'completed'},200,randomUUID(),'PATCH');
  await write(token, '/online-orders/native-online-main', reaccept,409,randomUUID(),'PATCH');
  const other = await start(await newProfile('Other online branch', {}, 'other-branch'));
  await write(other, '/online-orders/native-online-other', {status:'cancelled'},200,randomUUID(),'PATCH');
  const socketPath='/online-orders/ws';
  await read(token,socketPath,426);
});

test('native online orders websocket uses the POS session and closes after revocation', async () => {
  const profile = await newProfile('Native online notifications', {});
  const token = await start(profile);
  const otherToken = await start(await newProfile('Other native notifications', {}, 'other-branch'));
  await prepare('UPDATE businesses SET enable_add_to_order=1,enable_submit_order=1,latitude=0,longitude=0 WHERE id=?','cafe').run();
  await prepare('UPDATE branches SET enable_submit_order=1,latitude=0,longitude=0 WHERE id=?',main).run();
  const WebSocketClient=require('ws');
  const url=new URL(prefix+'/online-orders/ws',await runtime.ready);url.protocol='ws:';
  const sockets=[];
  const once=(socket,type)=>new Promise((resolve,reject)=>{
    const timeout=setTimeout(()=>reject(new Error('Expected '+type)),5000);
    socket.addEventListener(type,event=>{clearTimeout(timeout);resolve(event);},{once:true});
  });
  const connect=async (token)=>{const socket=new WebSocketClient(url,{headers:{authorization:'Bearer '+token}});sockets.push(socket);await once(socket,'open');return socket;};
  try {
    const socket=await connect(token),other=await connect(otherToken);
    const foreign=[];other.addEventListener('message',e=>foreign.push(e.data));
    const received=[];socket.addEventListener('message',e=>received.push(e.data));
    const submit=()=>request('/api/public/businesses/cafe/orders',null,'POST',{
      submissionId:randomUUID(),deviceId:randomUUID(),tableToken:'public-a',tableId:'table-a',
      latitude:0,longitude:0,expectedCurrency:'USD',items:[{productId:'food-product',expectedPrice:1,quantity:1}],
    });
    const incoming=once(socket,'message');
    const receipt=await status(await submit(),201);
    assert.equal(JSON.parse((await incoming).data).order.id,receipt.orderId);
    assert.equal(foreign.length,0);
    await status(await request(prefix+'/sessions/current',token,'DELETE'),200);
    await read(token,'/online-orders',401);
    assert.equal(await prepare('SELECT count(*) AS count FROM pos_sessions WHERE token_hash=?',createHash('sha256').update(token).digest('hex')).first('count'),0);
    const replacement=await connect(await start(profile));
    const nextEvent=once(replacement,'message');
    const nextReceipt=await status(await submit(),201);
    assert.equal(JSON.parse((await nextEvent).data).order.id,nextReceipt.orderId);
    // Miniflare's upgrade bridge can retain CLOSING until its TCP timeout.
    // Verify revocation initiates closure and delivers no subsequent order.
    for(let i=0;i<40 && socket.readyState===WebSocketClient.OPEN;i++)
      await new Promise(resolve=>setTimeout(resolve,50));
    assert.ok(socket.readyState>=WebSocketClient.CLOSING);
    assert.equal(received.length,1);
    assert.equal(foreign.length,0);
  } finally {
    await Promise.all(sockets.map(socket=>new Promise(resolve=>{
      if(socket.readyState===WebSocketClient.CLOSED)return resolve();
      const timeout=setTimeout(()=>socket.terminate(),2000);
      socket.on('error',()=>{});
      socket.once('close',()=>{clearTimeout(timeout);resolve();});
      if(socket.readyState===WebSocketClient.OPEN)socket.close(1000,'Test complete');
      else if(socket.readyState===WebSocketClient.CONNECTING)socket.terminate();
    })));
  }
});

test("POS owner Admin Control shows the browser workspace and enforces its access rules", async () => {
  const f = await saleTypeFixture("pos-control-owner");
  const profile = await f.profile("Front register");
  const origin = "http://localhost:5173";
  const handoff = async (parent, user) => {
    const { code } = await status(await request(prefix + "/auth/admin-control", parent, "POST", {
      origin, operator_id: user, business_id: f.business, profile_id: profile.id,
    }), 200);
    const { token } = await status(await request("/api/auth/pos-control", null, "POST", { code }, undefined, { origin }), 200);
    return token;
  };
  const pages = async (token) => (await status(await request("/api/admin/workspace-access", token), 200)).accessibleControlPages;
  const parent = await start(profile, f.discovery);
  const owner = await handoff(parent, f.owner);
  const browserPages = await pages(f.token);
  for (const page of ["sellingOverview", "salesList", "posProfiles", "users", "tags", "branches"]) {
    assert.ok(browserPages.includes(page), page);
  }
  assert.deepEqual(await pages(owner), browserPages);
  for (const path of [setup + "/profiles", "/api/admin/users", "/api/admin/branches/" + f.branch]) {
    await status(await request(path, owner), 200);
  }

  const base = setup + "/sales";
  const options = await status(await request(base + "/form-options", owner), 200);
  const { id: customer } = options.customers.find(row => row.is_walk_in);
  const saved = await status(await request(base + "?profile_id=" + profile.id, owner, "POST", {
    customer_id: customer, sale_type: "take_away", lines: [{ ...f.line, line_key: "coffee" }],
  }, randomUUID()), 201);
  assert.equal(saved.created_by_name, f.owner);

  await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id=?", '["posProfiles"]', f.business).run();
  assert.deepEqual(await pages(owner), await pages(f.token));
  assert.ok(!(await pages(owner)).includes("posProfiles"));
  await status(await request(setup + "/profiles", owner), 403);

  const manager = f.business + "-manager";
  await account(manager, f.business, "manager");
  const managerPos = await start(profile, await login(manager, f.business));
  const managerControl = await handoff(managerPos, manager);
  const managerPages = await pages(managerControl);
  assert.ok(!managerPages.includes("users") && !managerPages.includes("salesList"));
  await status(await request("/api/admin/users", managerControl), 403);
  await status(await request(setup + "/sales", managerControl), 403);

  await status(await request(prefix + "/sessions/current", parent, "DELETE"), 200);
  await status(await request("/api/admin/workspace-access", owner), 401);
  await pages(f.token);
});

test("Super Control switches gate native POS features by branch", async () => {
  const f = await saleTypeFixture("branch-pos-features");
  const otherBranch = await prepare("SELECT id FROM branches WHERE business_id=? AND is_default=1", f.business).first("id");
  const proxy = await runtime.getWorker("sidebar-test");
  const settings = async (patch, expected = 200, branch = f.branch, business = f.business) => status(await proxy.fetch("http://test/", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ action: "pos-features", business, branch, settings: patch }),
  }), expected);
  const defaults = { booking: true, online_order: true, customer_display: true, manage: true };
  const disabled = { booking: false, online_order: false, customer_display: false, manage: false };
  assert.deepEqual((await settings()).pos_feature_setting, defaults);
  await settings({ booking: "false" }, 400);
  await settings({ catalog: false }, 400);
  await settings({ booking: false }, 404, f.branch, "other-business");

  const profile = await f.profile("Disabled features");
  const token = await start(profile, f.discovery);
  assert.deepEqual((await read(token, "/context")).pos_feature_setting, defaults);
  assert.deepEqual((await settings(disabled)).pos_feature_setting, disabled);
  assert.deepEqual((await settings(undefined, 200, otherBranch)).pos_feature_setting, defaults);
  assert.deepEqual((await read(token, "/context")).pos_feature_setting, disabled);
  for (const path of ["/bookings/arrivals", "/online-orders", "/settings/customer-display", "/manage/products", "/manage/categories"]) {
    assert.equal((await read(token, path, 403)).code, "POS_FEATURE_DISABLED", path);
  }
  await read(token, "/catalog");
  await read(token, "/tables");
  await status(await request(`/api/admin/branches/${f.branch}/pos-features`, f.token, "PATCH", { manage: true }), 404);
  assert.deepEqual((await settings({ manage: true })).pos_feature_setting, { ...disabled, manage: true });
  await read(token, "/manage/products");
  assert.equal(await prepare("SELECT COUNT(*) AS n FROM super_admin_audit_log WHERE business_id=? AND action='branch.pos_features_updated'", f.business).first("n"), 2);
});

test('Control module visibility persists independently of pages and blocks module pages without changing POS access',async()=>{
  const f=await saleTypeFixture('control-module-visibility'),other=await saleTypeFixture('control-modules-other');
  const features=['overview','business','appearance','catalog','menus','priceLists','managePrices','orders','bookings','telegramNotifications','reports','tables','banners','qrDesigns'];
  await db.batch([
    prepare("INSERT INTO subscription_plans(id,code,name,pos_enabled,features_json) VALUES (?,?,?,1,?)",f.business,f.business,'All modules',JSON.stringify(features)),
    prepare("INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES (?,?,?,'active') ON CONFLICT(business_id) DO UPDATE SET plan_id=excluded.plan_id,status='active'",f.business,f.business,f.business),
    prepare("INSERT INTO business_booking_settings(business_id,enabled) VALUES (?,1) ON CONFLICT(business_id) DO UPDATE SET enabled=1",f.business),
  ]);
  const proxy=await runtime.getWorker('sidebar-test');
  const rpc=async(action,settings,expected=200,actor)=>status(await proxy.fetch('http://test/',{method:'POST',headers:{'content-type':'application/json'},body:JSON.stringify({business:f.business,action,settings,actor})}),expected);
  const set=(disabledControlModules,disabledControlPages=['priceLists'],expected=200)=>rpc('set',{disabledControlPages,disabledControlModules},expected);
  const access=async(token=f.token)=>(await status(await request('/api/admin/workspace-access',token),200)).accessibleControlPages;
  const otherBefore=await access(other.token);
  const profile=await f.profile('Module independent POS'),posToken=await start(profile,f.discovery);
  assert.ok((await access()).includes('bookings'));assert.ok((await access()).includes('telegramNotifications'));
  assert.ok((await access()).includes('branches'), 'Branches inherit existing Business plan access');
  assert.ok((await access()).includes('employeeOverview'), 'Employees inherit Business plan access');
  await status(await request('/api/admin/bookings',f.token),200);
  assert.deepEqual(await set(['menu']),{disabledControlPages:['priceLists'],disabledControlModules:['menu']});
  let detail=await rpc('detail');assert.deepEqual(detail.business.disabledControlModules,['menu']);assert.deepEqual(detail.business.disabledControlPages,['priceLists']);
  const menuPages=['overview','appearance','banners','qrDesigns','reports'];
  assert.ok((await access()).every(page=>!menuPages.includes(page)));
  await status(await request('/api/admin/products',f.token),200);
  await status(await request('/api/admin/catalog',f.token),200);
  assert.ok((await access()).includes('products'));assert.ok((await access()).includes('productCategories'));
  await read(posToken,'/catalog');
  assert.deepEqual(await rpc('set',{disabledControlPages:['priceLists']}),{disabledControlPages:['priceLists']});
  assert.deepEqual((await rpc('detail')).business.disabledControlModules,['menu']);
  await set([]);assert.ok((await access()).includes('catalog'));assert.ok(!(await access()).includes('priceLists'));
  await set(['business']);
  for(const path of ['/api/admin/users','/api/admin/users/options','/api/admin/business','/api/admin/telegram-notifications'])
    assert.equal((await status(await request(path,f.token),403)).code,'CONTROL_PAGE_DISABLED');
  assert.ok((await access()).every(page=>!['business','users','telegramNotifications'].includes(page)));
  assert.ok((await access()).includes('employeeOverview'), 'Employee Management has independent module visibility');
  await set(['employees']);
  assert.equal((await status(await request('/api/admin/employees/overview',f.token),403)).code,'CONTROL_PAGE_DISABLED');
  await set(['service']);
  for(const path of ['/api/admin/bookings','/api/admin/orders'])assert.equal((await status(await request(path,f.token),403)).code,'CONTROL_PAGE_DISABLED');
  assert.ok((await access()).every(page=>!['orders','bookings'].includes(page)));
  assert.ok((await access()).includes('tables'), 'Table Management belongs to Selling');
  await status(await request('/api/admin/tables',f.token),200);
  await set(['selling']);
  assert.ok(!(await access()).includes('tables'));
  assert.equal((await status(await request('/api/admin/tables',f.token,'POST',{}),403)).code,'CONTROL_PAGE_DISABLED');
  await set(['service']);
  assert.equal(await prepare('SELECT enabled FROM business_booking_settings WHERE business_id=?',f.business).first('enabled'),1);
  for(const invalid of [['design'],['menu','menu'],'menu',null,[1]])await set(invalid,['priceLists'],400);
  await rpc('set',{disabledControlPages:[],disabledControlModules:[]},403,'');
  assert.deepEqual((await rpc('detail')).business.disabledControlModules,['service']);
  await set(['menu','products','service','selling','employees','business']);assert.deepEqual(await access(),[]);
  await read(posToken,'/context');
  assert.deepEqual(await access(other.token),otherBefore);
  await set([]);detail=await rpc('detail');assert.deepEqual(detail.business.disabledControlPages,['priceLists']);
  assert.ok((await access()).includes('users'));assert.ok((await access()).includes('bookings'));assert.ok((await access()).includes('telegramNotifications'));
});


async function supportSessionFor(business) {
  const proxy=await runtime.getWorker("sidebar-test");
  const result=await status(await proxy.fetch("http://test/",{method:"POST",headers:{"content-type":"application/json"},
    body:JSON.stringify({action:"support",business})}),200);
  const token=new URLSearchParams(new URL(result.handoffUrl).hash.slice(1)).get("auth");
  assert.ok(token);return token;
}

const supportSellingPages=["sellingOverview","salesList","posCustomers","posProfiles","documentSeries","posSaleTypes","posPaymentTypes","deliveryCompanies","printers"];
const supportSellingPaths=["/overview","/sales","/customers","/profiles","/document-series","/sale-types","/payment-types","/delivery-companies","/printers"];

test("Super Admin support sessions access enabled Selling pages and manage their business settings",async()=>{
  const f=await saleTypeFixture("support-selling-crud");
  const profile=await f.profile("Existing register");
  const native=await start(profile,f.discovery);
  const bill=await write(native,"/sales",{lines:[f.line]});
  const token=await supportSessionFor(f.business);
  const api=(path,method="GET",body,expected=200)=>adminWrite(path,method,body,expected,token);
  const access=await status(await request("/api/admin/workspace-access",token),200);
  assert.deepEqual(access.accessibleControlPages.filter(p=>supportSellingPages.includes(p)).toSorted(),supportSellingPages.toSorted());
  const workspace=await status(await request("/api/admin/workspace",token),200);
  assert.equal(workspace.business.id,f.business);assert.equal(workspace.supportSession.actorEmail,"super@example.test");
  assert.equal(access.accessibleControlPages.includes("users"),false);
  for(const path of supportSellingPaths)await api(path);
  assert.equal((await api("/currency-exchanges")).can_change_exchange_rate, true);
  const supportFx = await status(await request(setup + "/currency-exchanges", token, "POST",
    { base_currency: "USD", khr_per_usd: "4100" }, randomUUID()), 201);
  assert.equal(supportFx.exchange_rate_decimal, "4100");
  assert.ok((await api("/sales")).sales.some(sale=>sale.id===bill.id));
  await api("/shift-audit");
  await api("/profile-options");await api("/profile-quota");
  assert.deepEqual((await api("/profile-users")).users.map(user=>user.id),[f.owner]);
  const created=await api("/profiles","POST",{name:"Support register",branch_id:f.branch,config:f.settings},201);
  const edited=await api("/profiles/"+created.id,"PATCH",{name:"Edited support register"});
  assert.equal(edited.name,"Edited support register");
  assert.equal((await api("/profiles/"+created.id)).id,created.id);
  const staff=f.business+"-staff";await account(staff,f.business,"editor");
  assert.deepEqual(await api("/profiles/"+created.id+"/grants","PUT",{user_ids:[staff]}),{user_ids:[staff]});
  assert.deepEqual(await api("/profiles/"+created.id+"/grants"),{user_ids:[staff]});
  const payment=await api("/payment-types","POST",{name:"Support QR",payment_type_group:"QR Payment",currency:"USD"},201);
  assert.equal((await api("/payment-types/"+payment.id,"PATCH",{name:"Edited support QR"})).name,"Edited support QR");
  const group=await api("/customer-groups","POST",{name:"Support customers"},201);
  const customer=await api("/customers","POST",{name:"Support customer",customer_group_id:group.id},201);
  assert.equal((await api("/customers/"+customer.id,"PATCH",{name:"Edited support customer"})).name,"Edited support customer");
  await api("/customers/"+customer.id,"DELETE");await api("/customer-groups/"+group.id,"DELETE");
  const series=await api("/document-series","POST",{name:"Support numbering",table_name:"sales",template:"SUP-{YYYY}-",reset:"yearly",digits:4},201);
  const changedSeries=await api("/document-series/"+series.id,"PATCH",{revision:series.revision,name:"Edited support numbering"});
  await api("/document-series/"+series.id+"/reset","POST",{revision:changedSeries.revision,expected_current:changedSeries.current,current:0});
  await api("/document-series/"+series.id,"DELETE");
  const types=await api("/sale-types");
  const updatedTypes=await api("/sale-types","PUT",{revision:types.revision,sale_types:[...types.sale_types,{code:"support_sale",name:"Support sale",enabled:true,sort_order:4}]});
  assert.ok(updatedTypes.sale_types.some(type=>type.code==="support_sale"));
  const companies=await api("/delivery-companies");
  const company=await api("/delivery-companies","POST",{revision:companies.revision,name:"Support courier"},201);
  const editedCompany=await api("/delivery-companies/"+company.delivery_company.id,"PATCH",{revision:company.revision,name:"Edited support courier"});
  await api("/delivery-companies/"+company.delivery_company.id,"DELETE",{revision:editedCompany.revision});
  const printer=await api("/printers","POST",{printer_name:"Support kitchen",printer_type:"KOT Printer",group_item_by:"Order"},201);
  assert.equal((await api("/printers/"+printer.id,"PATCH",{printer_name:"Edited support kitchen"})).printer_name,"Edited support kitchen");
  await api("/printers/"+printer.id+"/products");
  assert.deepEqual(await api("/printers/"+printer.id+"/products","POST",{product_ids:[f.product]}),{matched:1,added:1,already_assigned:0});
  assert.equal((await api("/printers/"+printer.id+"/products","POST",{product_ids:[f.product]})).already_assigned,1);
  await api("/printers/"+printer.id,"DELETE",undefined,409);
  await prepare("DELETE FROM product_printers WHERE business_id=? AND printer_id=?",f.business,printer.id).run();
  await api("/printers/"+printer.id,"DELETE");
  await api("/profiles/"+created.id,"PATCH",{is_active:false});
  await status(await request("/api/admin/users",token),403);
  await read(token,"/context",401);
  assert.equal((await read(native,"/sales/"+bill.id)).id,bill.id);
  assert.equal(await prepare("SELECT COUNT(*) AS n FROM super_admin_audit_log WHERE business_id=? AND action='support_session.created'",f.business).first("n"),1);
});

test("support Selling management keeps tenant, hidden page, module and session boundaries",async()=>{
  const f=await saleTypeFixture("support-selling-scopes"),other=await saleTypeFixture("support-selling-foreign");
  const token=await supportSessionFor(f.business);
  const api=(path,method="GET",body,expected=200)=>adminWrite(path,method,body,expected,token);
  const foreignProfile=await other.profile("Foreign register");
  const foreignCustomer=await adminWrite("/customers","POST",{name:"Foreign customer"},201,other.token);
  const foreignPrinter=await adminWrite("/printers","POST",{printer_name:"Foreign kitchen",printer_type:"KOT Printer",group_item_by:"Order"},201,other.token);
  const foreignSeries=(await other.options()).document_series[0];
  const snapshot=await prepare("SELECT selling_settings_json FROM businesses WHERE id=?",other.business).first("selling_settings_json");
  for(const path of ["/profiles/"+foreignProfile.id,"/payment-types/"+other.settings.default_payment_type_id,
    "/customers/"+foreignCustomer.id,"/printers/"+foreignPrinter.id,"/document-series/"+foreignSeries.id,
    "/delivery-companies/"+other.deliveryCompany.id]){
    await api(path,"GET",undefined,404);await api(path,"PATCH",{name:"Wrong business",printer_name:"Wrong business"},404);
  }
  await api("/profiles/"+foreignProfile.id+"/grants","PUT",{user_ids:[]},404);
  await api("/printers/"+foreignPrinter.id+"/products","POST",{product_ids:[f.product]},404);
  await api("/profiles","POST",{name:"Wrong branch",branch_id:other.branch,config:f.settings},400);
  await api("/printers","POST",{business_id:other.business,printer_name:"Wrong owner"},400);
  assert.equal(await prepare("SELECT selling_settings_json FROM businesses WHERE id=?",other.business).first("selling_settings_json"),snapshot);
  assert.equal(await prepare("SELECT name FROM pos_profiles WHERE id=?",foreignProfile.id).first("name"),"Foreign register");
  assert.equal(await prepare("SELECT name FROM pos_customers WHERE id=?",foreignCustomer.id).first("name"),"Foreign customer");
  assert.equal(await prepare("SELECT printer_name FROM printers WHERE id=?",foreignPrinter.id).first("printer_name"),"Foreign kitchen");
  for(let i=0;i<supportSellingPages.length;i++){
    const page=supportSellingPages[i],path=supportSellingPaths[i];
    await prepare("UPDATE businesses SET disabled_control_pages_json=? WHERE id=?",JSON.stringify([page]),f.business).run();
    const visible=(await status(await request("/api/admin/workspace-access",token),200)).accessibleControlPages;
    assert.equal(visible.includes(page),false,page);
    assert.equal((await api(path,"GET",undefined,403)).code,"CONTROL_PAGE_DISABLED");
    assert.equal((await api(path,"POST",{},403)).code,"CONTROL_PAGE_DISABLED");
  }
  await prepare("UPDATE businesses SET disabled_control_pages_json='[]',disabled_control_modules_json=? WHERE id=?",JSON.stringify(["selling"]),f.business).run();
  assert.equal((await status(await request("/api/admin/workspace-access",token),200)).accessibleControlPages.some(p=>supportSellingPages.includes(p)),false);
  for(const path of supportSellingPaths){assert.equal((await api(path,"GET",undefined,403)).code,"CONTROL_PAGE_DISABLED");assert.equal((await api(path,"POST",{},403)).code,"CONTROL_PAGE_DISABLED");}
  await prepare("UPDATE businesses SET disabled_control_modules_json='[]' WHERE id=?",f.business).run();
  await api("/payment-types");
  await prepare("UPDATE memberships SET role='editor' WHERE business_id=? AND user_id=?",f.business,f.owner).run();
  assert.equal((await status(await request("/api/admin/workspace-access",token),200)).accessibleControlPages.some(p=>supportSellingPages.includes(p)),false);
  await api("/payment-types","POST",{name:"Denied",currency:"USD"},403);
  await prepare("UPDATE memberships SET role='owner' WHERE business_id=? AND user_id=?",f.business,f.owner).run();
  await prepare("UPDATE sessions SET expires_at=datetime('now','-1 minute') WHERE token_hash=?",createHash('sha256').update(token).digest('hex')).run();
  await status(await request("/api/admin/workspace-access",token),401);
  await api("/printers","POST",{printer_name:"Expired"},401);
  const replacement=await supportSessionFor(f.business);
  await prepare("DELETE FROM sessions WHERE token_hash=?",createHash('sha256').update(replacement).digest('hex')).run();
  await status(await request("/api/admin/workspace-access",replacement),401);
});

test("support Selling sessions still enforce POS plan eligibility and active profile quotas",async()=>{
  const f=await saleTypeFixture("support-selling-plan");
  await f.profile("Only allowed register");
  await db.batch([
    prepare("INSERT INTO subscription_plans(id,code,name,pos_enabled,max_pos_profiles) VALUES (?,?,?,1,1)",f.business,f.business,"Support quota"),
    prepare("INSERT INTO business_subscriptions(id,business_id,plan_id,status) VALUES (?,?,?,'active') ON CONFLICT(business_id) DO UPDATE SET plan_id=excluded.plan_id,status='active'",f.business,f.business,f.business),
  ]);
  const token=await supportSessionFor(f.business);
  assert.equal((await adminWrite("/profiles","POST",{name:"Excess register",branch_id:f.branch,config:f.settings},409,token)).code,"PLAN_POS_PROFILE_LIMIT");
  assert.equal((await adminWrite("/profile-quota","GET",undefined,200,token)).active,1);
  await prepare("UPDATE subscription_plans SET pos_enabled=0 WHERE id=?",f.business).run();
  assert.equal((await status(await request("/api/admin/workspace-access",token),200)).accessibleControlPages.some(p=>supportSellingPages.includes(p)),false);
  assert.equal((await adminWrite("/printers","GET",undefined,403,token)).code,"PLAN_POS_DISABLED");
  assert.equal((await adminWrite("/printers","POST",{printer_name:"Plan disabled"},403,token)).code,"PLAN_POS_DISABLED");
});


test("Admin operation lists filter before pagination and isolate business records and options", async () => {
  const f = await saleTypeFixture("admin-operations-list");
  const other = await saleTypeFixture("admin-operations-foreign");
  const profile = await f.profile("Till 100%_ Main");
  const foreignProfile = await other.profile("Foreign till");
  const statements = [];
  for (let index = 0; index < 28; index++) {
    const day = f.business + "_day_" + String(index).padStart(2, "0");
    const shift = f.business + "_shift_" + String(index).padStart(2, "0");
    const date = index === 27 ? "2026-12-01" : "2026-11-30";
    const closed = index === 27 ? null : "2026-11-30T18:00:00Z";
    statements.push(
      prepare(`INSERT INTO working_days(id,business_id,branch_id,business_date,timezone,opened_at,opened_by,closed_at,closed_by,document_number,base_currency)
        VALUES (?,?,?,?,'Asia/Phnom_Penh','2026-11-30T08:00:00Z',?,?,? ,?,'USD')`,
        day, f.business, f.branch, date, f.owner, closed, closed ? f.owner : null, "WD-" + index),
      prepare(`INSERT INTO cashier_shifts(id,business_id,branch_id,profile_id,working_day_id,business_date,opened_at,opened_by,closed_at,closed_by,payment_types_json,base_currency,exchange_rate,document_number,note)
        VALUES (?,?,?,?,?,?,'2026-11-30T09:00:00Z',?,?,?,'[]','USD','4100',?,'Morning 100%_')`,
        shift, f.business, f.branch, profile.id, day, date, f.owner, closed, closed ? f.owner : null, "SHIFT-" + index),
    );
  }
  await db.batch(statements);
  const get = (path, expected = 200, token = f.token) => adminWrite(path, "GET", undefined, expected, token);
  for (const kind of ["working-days", "cashier-shifts"]) {
    const first = await get("/" + kind);
    const second = await get("/" + kind + "?page=2");
    assert.equal(first.total, 28);
    assert.equal(first.records.length, 25);
    assert.equal(first.has_more, true);
    assert.equal(second.records.length, 3);
    assert.equal(second.has_more, false);
    assert.equal(new Set([...first.records, ...second.records].map(row => row.id)).size, 28);
    const filtered = await get("/" + kind + "?business_date_from=2026-11-30&business_date_to=2026-11-30&status=closed&branch_id=" + f.branch + "&page_size=10&page=2");
    assert.equal(filtered.total, 27);
    assert.equal(filtered.records.length, 10);
    assert.ok(filtered.records.every(row => row.business_date === "2026-11-30" && row.closed_at));
    assert.equal((await get("/" + kind + "?status=open")).total, 1);
    assert.equal((await get("/" + kind, 200, other.token)).total, 0);
    const options = await get("/" + kind + "/filter-options");
    assert.ok(options.profiles.some(row => row.id === profile.id));
    assert.equal(options.profiles.some(row => row.id === foreignProfile.id), false);
    assert.equal((await get("/" + kind + "?branch_id=" + other.branch)).total, 0);
    assert.equal((await get("/" + kind + "?query=" + encodeURIComponent("100%_X"))).total, 0);
    for (const query of ["status=paid", "business_date_from=2026-02-30", "business_date_to=bad", "business_date_from=2026-12-02&business_date_to=2026-12-01", "page_size=101", "query=" + "x".repeat(121), "branch_id=%27bad"])
      await get("/" + kind + "?" + query, 400);
  }
  assert.equal((await get("/cashier-shifts?query=" + encodeURIComponent("100%_"))).total, 28);
  assert.equal((await get("/cashier-shifts?query=SHIFT-27")).records[0].document_number, "SHIFT-27");
  assert.equal((await get("/cashier-shifts?working_day_id=" + f.business + "_day_00")).total, 1);
  assert.equal((await get("/cashier-shifts?profile_id=" + foreignProfile.id)).total, 0);
});

test("Admin operation details reconcile live and closed shifts and enforce page, tenant and support access", async () => {
  const f = await saleTypeFixture("admin-operations-detail");
  const other = await saleTypeFixture("admin-operations-detail-other");
  const paymentId = f.settings.payment_types[0].id;
  const profile = await f.profile("Detail register", {
    working_day_enabled: true, cashier_shift_enabled: true,
    payment_types: [{ id: paymentId, currency: "USD", allow_cash_float: true }],
  });
  const native = await start(profile, f.discovery);
  const day = await write(native, "/working-days", {});
  const shift = await write(native, "/cashier-shifts", { opening_cash: [f.tender(1000)], note: "Morning shift" });
  await write(native, "/cashier-shifts/" + shift.id + "/cash-floats", { ...f.tender(250), kind: "cash_in", reason: "Top up" });
  const bill = await write(native, "/sales", { lines: [f.line] });
  await write(native, "/sales/" + bill.id + "/checkout", { revision: bill.revision, expected_total_minor: bill.total_minor, payments: [f.tender(bill.total_minor)] }, 200);
  const get = (path, expected = 200, token = f.token) => adminWrite(path, "GET", undefined, expected, token);
  const detail = await get("/cashier-shifts/" + shift.id);
  assert.equal(detail.record.note, "Morning shift");
  assert.equal(detail.record.profile_name, "Detail register");
  assert.equal(detail.record.working_day_id, day.id);
  assert.equal(detail.record.opened_by_name, f.owner);
  assert.equal(detail.summary.sales[0].amount_minor, bill.total_minor);
  assert.equal(detail.summary.payments[0].amount_minor, bill.total_minor);
  assert.equal(detail.summary.drawer_counts[0].expected_minor, 1250 + bill.total_minor);
  assert.equal(detail.summary.movements.length, 2);
  assert.equal(detail.summary.closing_counts.length, 0);
  let dayDetail = await get("/working-days/" + day.id);
  assert.equal(dayDetail.record.open_shift_count, 1);
  assert.equal(dayDetail.summary.shifts[0].document_number, shift.document_number);
  assert.equal(dayDetail.summary.sales[0].amount_minor, bill.total_minor);
  const preview = await reconciliation(native, shift);
  await write(native, "/cashier-shifts/" + shift.id + "/close", {
    activity_revision: preview.activity_revision,
    counts: preview.counts.map(row => ({ payment_type_id: row.payment_type_id, currency: row.currency, declared_minor: row.expected_minor - 5, note: "Short five cents" })),
  }, 200);
  const closed = await get("/cashier-shifts/" + shift.id);
  assert.ok(closed.record.closed_at);
  assert.equal(closed.record.variance_rows, 1);
  assert.equal(closed.summary.closing_counts[0].variance_minor, -5);
  assert.equal(closed.summary.closing_counts[0].note, "Short five cents");
  await write(native, "/working-days/" + day.id + "/close", {}, 200);
  dayDetail = await get("/working-days/" + day.id);
  assert.equal(dayDetail.record.open_shift_count, 0);
  assert.equal(dayDetail.summary.closing_counts[0].variance_minor, -5);
  const support = await supportSessionFor(f.business);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"salesList\",\"posProfiles\"]' WHERE id=?", f.business).run();
  for (const path of ["/working-days/" + day.id, "/cashier-shifts/" + shift.id]) {
    await get(path);
    await get(path, 200, support);
    await get(path, 404, other.token);
    await adminWrite(path, "POST", {}, 404, f.token);
  }
  await get("/working-days/missing", 404);
  await get("/cashier-shifts/missing", 404);
  await db.batch([
    prepare("UPDATE working_days SET closed_by=? WHERE id=?", other.owner, day.id),
    prepare("UPDATE cashier_shifts SET closed_by=? WHERE id=?", other.owner, shift.id),
    prepare("UPDATE cash_floats SET created_by=? WHERE shift_id=?", other.owner, shift.id),
  ]);
  assert.equal((await get("/working-days/" + day.id)).record.closed_by_name, null);
  const privateShift = await get("/cashier-shifts/" + shift.id);
  assert.equal(privateShift.record.closed_by_name, null);
  assert.ok(privateShift.summary.movements.every(row => row.created_by_name === null));
  assert.equal((await get("/cashier-shifts?query=" + other.owner)).total, 0);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"workingDays\"]' WHERE id=?", f.business).run();
  assert.equal((await get("/working-days/" + day.id, 403)).code, "CONTROL_PAGE_DISABLED");
  await get("/working-days/filter-options", 403, support);
  await get("/cashier-shifts/" + shift.id);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[]',disabled_control_modules_json='[\"selling\"]' WHERE id=?", f.business).run();
  await get("/working-days", 403);
  await get("/cashier-shifts/" + shift.id, 403, support);
});

test("Admin operation summary reports reconcile guests, taxes, revenue groups, all transactions and void reasons", async () => {
  const f = await saleTypeFixture("operation-summary-report");
  const foreign = await saleTypeFixture("operation-summary-other");
  await db.batch([
    prepare("UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.revenue_groups',json(?)) WHERE id=?", JSON.stringify([{ id: "general", name: "Food", enabled: true }, { id: "drinks", name: "Drink", enabled: true }]), f.business),
    prepare("UPDATE products SET price_cents=1000 WHERE id=?", f.product),
  ]);
  const drinkId = f.business + "_drink";
  await prepare("INSERT INTO products(id,business_id,category_id,name,slug,price_cents,revenue_group) SELECT ?,business_id,category_id,'Juice','juice',500,'drinks' FROM products WHERE id=?", drinkId, f.product).run();
  const qrReport = await adminWrite("/payment-types", "POST", { name: "Report QR", kind: "qr", currency: "USD" }, 201, f.token);
  const config = { working_day_enabled: true, cashier_shift_enabled: true, prompt_guest_cover: true, tax_rules: [compoundTax], default_tax_rule_id: compoundTax.id,
    payment_types: [{ ...f.settings.payment_types[0], allow_cash_float: true }, { id: qrReport.id, currency: "USD", allow_cash_float: false }] };
  const profile = await f.profile("Main counter", config);
  const secondProfile = await f.profile("Garden bar", config);
  const native = await start(profile, f.discovery);
  const day = await write(native, "/working-days", {});
  const shift = await write(native, "/cashier-shifts", { opening_cash: [f.tender(1000)] });
  await write(native, "/cashier-shifts/" + shift.id + "/cash-floats", { ...f.tender(250), kind: "cash_in", reason: "Top up" });
  await write(native, "/cashier-shifts/" + shift.id + "/cash-floats", { ...f.tender(100), kind: "cash_out", reason: "Safe drop" });
  const api = (kind, id, token = f.token, expected = 200) => adminWrite(`/${kind}/${id}/summary-report`, "GET", undefined, expected, token);
  assert.equal((await api("cashier-shifts", shift.id)).sales.length, 0);
  let bill = await write(native, "/sales", { lines: [f.line, { product_id: drinkId, quantity: 1 }], guest_cover: 3, bill_discount: { amount_minor: 100, note: "Loyalty discount" } });
  bill = await write(native, "/sales/" + bill.id + "/checkout", { revision: bill.revision, expected_total_minor: bill.total_minor, tip_minor: 50, payments: [f.tender(bill.total_minor + 50 - 100), { payment_type_id: qrReport.id, currency: "USD", amount_minor: 100 }] }, 200);
  const cancelled = await write(native, "/sales", { lines: [f.line], guest_cover: 1 });
  await write(native, "/sales/" + cancelled.id + "/cancel", { revision: cancelled.revision, reason: "Customer left" }, 200);
  let returned = await write(native, "/sales", { lines: [f.line], guest_cover: 2 });
  returned = await write(native, "/sales/" + returned.id + "/checkout", { revision: returned.revision, expected_total_minor: returned.total_minor, payments: [f.tender(returned.total_minor)] }, 200);
  const reversal = await write(native, "/sales/" + returned.id + "/reverse", { reason: "Returned meal" });
  const report = await api("cashier-shifts", shift.id);
  assert.equal(report.kind, "cashier-shifts");
  assert.equal(report.transactions.find(row=>row.id===bill.id).discount_minor,bill.discount_minor);
  assert.equal((await api('working-days',day.id)).transactions.find(row=>row.id===bill.id).discount_minor,bill.discount_minor);
  assert.ok(report.void_bills.every(row=>Number.isSafeInteger(row.discount_minor)));
  assert.equal(report.record.document_number, shift.document_number);
  assert.deepEqual(report.profiles, ["Main counter"]);
  assert.equal(report.sales[0].paid_bills, 2);
  assert.equal(report.sales[0].guests, 5, "refunds must not count the original guests again");
  assert.equal(report.sales[0].billed_minor, bill.total_minor + returned.total_minor);
  assert.equal(report.sales[0].amount_minor, bill.total_minor);
  assert.equal(report.sales[0].tip_minor, 50);
  assert.equal(report.products.reduce((sum, product) => sum + product.quantity_units, 0), 2000);
  assert.equal(report.products.reduce((sum, product) => sum + product.subtotal_minor, 0), bill.subtotal_minor);
  assert.equal(report.cash_drawers.length, 1, "QR payments must not create a cash drawer");
  assert.equal(report.cash_drawers[0].opening_minor, 1000);
  assert.equal(report.cash_drawers[0].cash_in_minor, 250);
  assert.equal(report.cash_drawers[0].cash_out_minor, 100);
  assert.equal(report.cash_drawers[0].sales_minor, bill.total_minor + 50 - 100);
  assert.equal(report.cash_drawers[0].expected_minor, 1150 + bill.total_minor + 50 - 100);
  assert.equal(report.cash_drawers[0].declared_minor, null);
  assert.equal(report.cash_movements.length, 3);
  assert.ok(report.cash_movements.some(movement => movement.reason === "Safe drop"));
  assert.equal(report.taxes.reduce((sum, tax) => sum + tax.amount_minor, 0), bill.tax_minor);
  assert.ok(report.taxes.some(tax => tax.name === compoundTax.tax_1_name && tax.rate === compoundTax.tax_1_rate));
  assert.equal(report.revenue_groups.reduce((sum, group) => sum + group.amount_minor, 0), bill.subtotal_minor - bill.discount_minor);
  assert.deepEqual(report.revenue_groups.map(group => group.name).sort(), ["Drink", "Food"]);
  assert.equal(report.payments.reduce((sum, payment) => sum + payment.amount_minor, 0), bill.total_minor + 50);
  assert.deepEqual(report.transactions.map(row => row.id).sort(), [bill.id, returned.id].sort());
  assert.equal(report.transactions.find(row => row.id === bill.id).tip_minor, 50);
  assert.equal(report.void_bills.find(row => row.id === cancelled.id).reason, "Customer left");
  assert.equal(report.void_bills.find(row => row.id === reversal.id).reason, "Returned meal");
  const otherNative = await start(secondProfile, f.discovery);
  const otherShift = await write(otherNative, "/cashier-shifts", {});
  let gardenBill = await write(otherNative, "/sales", { lines: [f.line], guest_cover: 1 });
  gardenBill = await write(otherNative, "/sales/" + gardenBill.id + "/checkout", { revision: gardenBill.revision, expected_total_minor: gardenBill.total_minor, payments: [f.tender(gardenBill.total_minor)] }, 200);
  const dayReport = await api("working-days", day.id);
  assert.deepEqual(dayReport.profiles, ["Garden bar", "Main counter"]);
  assert.equal(dayReport.sales[0].paid_bills, 3);
  assert.equal(dayReport.sales[0].guests, 6);
  assert.equal(dayReport.sales[0].amount_minor, bill.total_minor + gardenBill.total_minor);
  assert.equal(dayReport.transactions.length, 3);
  assert.equal(dayReport.void_bills.length, 2);
  assert.equal(dayReport.cash_drawers.length, 2);
  assert.equal(dayReport.products.reduce((sum, product) => sum + product.quantity_units, 0), 3000);
  const drawerPreview = await reconciliation(native, shift);
  await write(native, "/cashier-shifts/" + shift.id + "/close", { activity_revision: drawerPreview.activity_revision,
    counts: drawerPreview.counts.map(row => ({ payment_type_id: row.payment_type_id, currency: row.currency,
      declared_minor: row.expected_minor - (row.payment_type_id === f.tender(0).payment_type_id ? 5 : 0),
      note: row.payment_type_id === f.tender(0).payment_type_id ? "Short five cents" : undefined })) }, 200);
  const closedDrawerReport = await api("cashier-shifts", shift.id);
  assert.equal(closedDrawerReport.cash_drawers[0].declared_minor, report.cash_drawers[0].expected_minor - 5);
  assert.equal(closedDrawerReport.cash_drawers[0].variance_minor, -5);
  assert.equal(closedDrawerReport.cash_drawers[0].note, "Short five cents");
  assert.equal((await api("working-days", day.id)).cash_drawers.find(row => row.shift_id === otherShift.id).declared_minor, null);
  assert.equal((await api("cashier-shifts", otherShift.id)).transactions.length, 1);
  const nativeShift = await read(native, '/cashier-shifts/' + shift.id + '/summary?include_bills=true');
  assert.deepEqual(nativeShift.revenue_rows.map(row => row.name).sort(), ['Drink', 'Food']);
  assert.equal(nativeShift.revenue_rows.reduce((sum, row) => sum + row.amount_minor, 0), bill.subtotal_minor - bill.discount_minor);
  assert.equal(nativeShift.sales[0].guests, 5);
  assert.equal(nativeShift.bill_rows.find(row => row.id === cancelled.id).reason, 'Customer left');
  const nativeDay = await read(native, '/working-days/' + day.id + '/summary?include_bills=true');
  assert.deepEqual(nativeDay.profile_names, ['Garden bar', 'Main counter']);
  assert.equal(nativeDay.sales[0].guests, 6);
  assert.equal(nativeDay.revenue_rows.reduce((sum, row) => sum + row.amount_minor, 0),
    bill.subtotal_minor - bill.discount_minor + gardenBill.subtotal_minor - gardenBill.discount_minor);
  const catalog = await read(native, '/catalog');
  assert.equal(catalog.products.find(row => row.id === f.product).revenue_group_name, 'Food');
  const support = await supportSessionFor(f.business);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"salesList\",\"posProfiles\"]' WHERE id=?", f.business).run();
  for (const [kind, id] of [["working-days", day.id], ["cashier-shifts", shift.id]]) {
    await api(kind, id, support);
    await api(kind, id, foreign.token, 404);
    await api(kind, "missing-id", f.token, 404);
    await adminWrite(`/${kind}/${id}/summary-report`, "POST", {}, 404, f.token);
  }
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"cashierShifts\"]' WHERE id=?", f.business).run();
  await api("cashier-shifts", shift.id, f.token, 403);
  await api("working-days", day.id);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"workingDays\"]' WHERE id=?", f.business).run();
  await api("working-days", day.id, support, 403);
});

test("Admin Sales filters combine date range, search, status, customer and table before pagination",async()=>{
  const f=await saleTypeFixture("admin-sales-filters");
  const profile=await f.profile("Filter register"),native=await start(profile,f.discovery);
  const bills=[];
  for(let i=0;i<28;i++){
    const bill=await write(native,"/sales",{lines:[f.line]});bills.push(bill);
    await prepare("UPDATE sales SET document_number=?,business_date=?,created_at=?,status='paid',customer_id=?,customer_name=?,table_id=?,table_code=?,table_label=?,total_minor=? WHERE business_id=? AND id=?",
      "INV-"+String(i+1).padStart(4,"0"),i<27?"2026-11-30":"2026-12-01","2026-11-30T10:00:00.000Z",f.business+"_customer","Alice 100%_ Shop",f.business+"_table","T01","Window",100+i,f.business,bill.id).run();
  }
  const get=async(params="",expected=200)=>adminWrite("/sales?"+params,"GET",undefined,expected,f.token);
  const all=await get();assert.equal(all.total,28);assert.equal(all.sales.length,25);assert.equal(all.has_more,true);
  // The Sales screen keeps an explicit empty branch_id in its route when the
  // user chooses All branches, including after clearing advanced filters.
  const allBranches=await get("branch_id=&sort_by=created_at&sort_direction=desc&page=1&page_size=25");
  assert.equal(allBranches.total,all.total);
  assert.deepEqual(allBranches.sales.map(s=>s.id),all.sales.map(s=>s.id));
  const cleared=await get("branch_id=&customer_id=&table_id=&profile_id=");
  assert.equal(cleared.total,all.total);
  const ordered=await get("sort_by=total_minor&sort_direction=asc&page_size=10&page=2");
  assert.equal(ordered.total,28);assert.equal(ordered.sales[0].total_minor,110);assert.equal(ordered.sales.at(-1).total_minor,119);
  assert.equal((await get("sort_by=total_minor&sort_direction=desc&page_size=1")).sales[0].id,bills[27].id);
  const params=new URLSearchParams({business_date_from:"2026-11-30",business_date_to:"2026-11-30",status:"paid",customer_id:f.business+"_customer",table_id:f.business+"_table",query:"alice 100%_",sort_by:"total_minor",sort_direction:"desc",page_size:"25"});
  const first=await get(params);assert.equal(first.total,27);assert.equal(first.sales.length,25);assert.equal(first.sales[0].id,bills[26].id);assert.equal(first.has_more,true);
  params.set("page","2");const second=await get(params);assert.equal(second.total,27);assert.equal(second.has_more,false);assert.deepEqual(second.sales.map(s=>s.id),[bills[1].id,bills[0].id]);
  assert.equal((await get("business_date=2026-12-01")).total,1);
  assert.equal((await get("business_date_from=2026-12-01")).total,1);
  assert.equal((await get("business_date_to=2026-11-30")).total,27);
  assert.equal((await get("query="+bills[0].id.slice(-8))).sales[0].id,bills[0].id);
  assert.equal((await get("query=inv-0028")).sales[0].document_number,"INV-0028");
  assert.equal((await get("query=window")).total,28);assert.equal((await get("query=filter%20register")).total,28);
  assert.equal((await get("query=100%25_")).total,28);assert.equal((await get("query=100%25_X")).total,0);
  assert.equal((await get("status=open")).total,0);
  const tie1=await get("page_size=10"),tie2=await get("page_size=10&page=2");
  assert.equal(new Set([...tie1.sales,...tie2.sales].map(s=>s.id)).size,20);
  assert.deepEqual((await get("page_size=10")).sales.map(s=>s.id),tie1.sales.map(s=>s.id));
  for(const invalid of ["business_date_from=2026-02-30","business_date_to=bad","business_date_from=2026-12-02&business_date_to=2026-12-01","business_date=2026-11-30&business_date_from=2026-11-01","sort_by=total_minor%20DESC","sort_direction=random","status=unknown","customer_id=%27bad","page_size=101","query="+"x".repeat(121)])await get(invalid,400);
});

test("Admin Sales filter options include tenant directories and historical snapshots with Sales page access",async()=>{
  const f=await saleTypeFixture("admin-sales-options"),other=await saleTypeFixture("admin-sales-options-foreign");
  const profile=await f.profile("Options register"),native=await start(profile,f.discovery);
  const bill=await write(native,"/sales",{lines:[f.line]});
  const customer=await adminWrite("/customers","POST",{name:"Current customer"},201,f.token);
  const foreignCustomer=await adminWrite("/customers","POST",{name:"Foreign customer"},201,other.token);
  const group=f.business+"_group",table=f.business+"_table";
  await db.batch([
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Main')",group,f.business,f.branch),
    prepare("INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token) VALUES (?,?,?,?,'T01','Garden',?)",table,f.business,f.branch,group,randomUUID()),
    prepare("UPDATE sales SET customer_id=?,customer_name='Historical customer',table_id=?,table_code='T99',table_label='Removed table' WHERE business_id=? AND id=?",f.business+"_old_customer",f.business+"_old_table",f.business,bill.id),
  ]);
  const api=async(path,expected=200,token=f.token)=>adminWrite(path,"GET",undefined,expected,token);
  const options=await api("/sales/filter-options");
  assert.ok(options.customers.some(c=>c.id===customer.id&&c.name==="Current customer"));
  assert.ok(options.customers.some(c=>c.id===f.business+"_old_customer"&&c.name==="Historical customer"));
  assert.ok(options.tables.some(t=>t.id===table&&t.code==="T01"&&t.branch_name==="Sale types"));
  assert.ok(options.tables.some(t=>t.id===f.business+"_old_table"&&t.label==="Removed table"));
  assert.equal(options.customers.some(c=>c.id===foreignCustomer.id),false);
  await prepare("UPDATE sales SET customer_id=?,customer_name='Old name',table_id=?,table_code='OLD',table_label='Old label' WHERE business_id=? AND id=?",customer.id,table,f.business,bill.id).run();
  const updated=await api("/sales/filter-options");
  assert.equal(updated.customers.filter(c=>c.id===customer.id).length,1);assert.equal(updated.customers.find(c=>c.id===customer.id).name,"Current customer");
  assert.equal(updated.tables.filter(t=>t.id===table).length,1);assert.equal(updated.tables.find(t=>t.id===table).label,"Garden");
  assert.equal((await api("/sales?customer_id="+foreignCustomer.id)).total,0);
  const foreignSales=await api("/sales",200,other.token);assert.equal(foreignSales.total,0);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"posProfiles\",\"posCustomers\",\"tables\"]' WHERE id=?",f.business).run();
  await api("/sales/filter-options");
  const support=await supportSessionFor(f.business);await api("/sales/filter-options",200,support);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"salesList\"]' WHERE id=?",f.business).run();
  assert.equal((await api("/sales/filter-options",403)).code,"CONTROL_PAGE_DISABLED");await api("/sales",403);await api("/sales/filter-options",403,support);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[]',disabled_control_modules_json='[\"selling\"]' WHERE id=?",f.business).run();
  await api("/sales/filter-options",403);
});

test("Sales reference labels shorten fallback IDs without changing document numbers or full references",async()=>{
  const result=await build({entryPoints:[resolve(root,"apps/control/src/utils/saleReference.ts")],bundle:true,write:false,format:"esm",platform:"node"});
  const {saleReferenceLabel,fullSaleReference}=await import("data:text/javascript;base64,"+Buffer.from(result.outputFiles[0].text).toString("base64"));
  const id="08193dc4-9a25-4d9d-9952-6f2dbcee79ab";
  for(const document_number of [null,"","  ",id])assert.equal(saleReferenceLabel({id,document_number}),"bcee79ab");
  assert.equal(saleReferenceLabel({id,document_number:"INV-0813"}),"INV-0813");
  assert.equal(fullSaleReference({id}),id);assert.equal(fullSaleReference({id,document_number:"INV-0813"}),"INV-0813");
});


test("Admin Sales column data includes close/create timestamps and selected sale fields without receipt payloads or foreign member names",async()=>{
  const f=await saleTypeFixture("admin-sales-column-data"),other=await saleTypeFixture("admin-sales-column-foreign");
  const profile=await f.profile("Export register"),native=await start(profile,f.discovery);
  const closed=await write(native,"/sales",{lines:[f.line]}),open=await write(native,"/sales",{lines:[f.line]});
  await db.batch([
    prepare("UPDATE sales SET status='paid',created_at='2026-11-30T01:00:00.000Z',settled_at='2026-12-01T02:00:00.000Z',settled_by=?,guest_cover=2,note='Export note',reason='Test reason',discount_minor=10,tip_minor=5 WHERE business_id=? AND id=?",f.owner,f.business,closed.id),
    prepare("UPDATE users SET display_name='Foreign private member name' WHERE id=?",other.owner),
    prepare("UPDATE sales SET created_by=? WHERE business_id=? AND id=?",other.owner,f.business,open.id),
  ]);
  const result=await adminWrite("/sales?sort_by=document_number&sort_direction=asc&page_size=100","GET",undefined,200,f.token);
  assert.equal(result.total,2);
  const paid=result.sales.find(row=>row.id===closed.id),pending=result.sales.find(row=>row.id===open.id);
  assert.equal(paid.settled_at,"2026-12-01T02:00:00.000Z");assert.equal(paid.created_at,"2026-11-30T01:00:00.000Z");
  assert.equal(paid.settled_by_name,f.owner);assert.equal(paid.created_by_name,f.owner);
  assert.equal(paid.note,"Export note");assert.equal(paid.reason,"Test reason");assert.equal(paid.guest_cover,2);
  assert.equal(paid.discount_minor,10);assert.equal(paid.tip_minor,5);assert.equal(typeof paid.subtotal_minor,"number");assert.equal(typeof paid.tax_1_amount,"number");
  assert.equal(paid.working_day_number,null);assert.equal(paid.cashier_shift_number,null);
  assert.equal(pending.settled_at,null);assert.ok(pending.created_at);assert.equal(pending.created_by_name,other.owner);
  assert.equal(result.sales.some(row=>Object.values(row).includes("Foreign private member name")),false);
  assert.equal("receipt_json" in paid,false);assert.equal("tax_rule_json" in paid,false);
  assert.equal((await adminWrite("/sales","GET",undefined,200,other.token)).total,0);
});


test("Admin Sales payment type filter matches active split payments, excludes change and reopened payments, and isolates tenant options",async()=>{
  const f=await saleTypeFixture("admin-sales-payment-filter"),other=await saleTypeFixture("admin-sales-payment-foreign");
  const cash=f.settings.default_payment_type_id;
  const qr=await adminWrite("/payment-types","POST",{name:"QR USD",payment_type_group:"QR Payment",currency:"USD"},201,f.token);
  const riel=await adminWrite("/payment-types","POST",{name:"Cash KHR",payment_type_group:"Cash",currency:"KHR"},201,f.token);
  const foreignCash=other.settings.default_payment_type_id;
  const profile=await f.profile("Payment filter register",{payment_types:[{id:cash,currency:"USD",allow_cash_float:false},{id:qr.id,currency:"USD",allow_cash_float:false},{id:riel.id,currency:"KHR",allow_cash_float:false}]});
  const native=await start(profile,f.discovery);
  const tender=(id,amount)=>({payment_type_id:id,currency:"USD",amount_minor:amount});
  async function paid(payments){
    const bill=await write(native,"/sales",{lines:[f.line]});
    return await write(native,"/sales/"+bill.id+"/checkout",{revision:bill.revision,expected_total_minor:bill.total_minor,payments},200);
  }
  const split=await paid([tender(cash,100),tender(qr.id,100)]);
  const cashOnly=await paid([tender(cash,200)]);
  const qrOnly=await paid([tender(qr.id,200)]);
  const reopenedPaid=await paid([tender(cash,200)]);
  await write(native,"/sales/"+reopenedPaid.id+"/reopen",{revision:reopenedPaid.revision,reason:"Correct payment"},200);
  const refund=await write(native,"/sales/"+qrOnly.id+"/reverse",{reason:"Refund customer"});
  // Legacy/imported ledgers can contain several entries for the same tender.
  await db.batch([
    prepare("UPDATE sale_payments SET amount_minor=100 WHERE sale_id=? AND entry_type='tender'",cashOnly.id),
    prepare("INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor) VALUES (?,?,99,?,'Cash USD','cash','USD','tender',100)",randomUUID(),cashOnly.id,cash),
    prepare("INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor) VALUES (?,?,100,?,'Cash KHR','cash','KHR','change',-1)",randomUUID(),cashOnly.id,riel.id),
  ]);
  const get=async(params="",expected=200,who=f.token)=>adminWrite("/sales?"+params,"GET",undefined,expected,who);
  const cashSales=await get("payment_type_id="+cash);
  assert.equal(cashSales.total,2);assert.deepEqual(cashSales.sales.map(s=>s.id).toSorted(),[split.id,cashOnly.id].toSorted());
  assert.equal(cashSales.sales.some(s=>s.id===reopenedPaid.id),false);
  const qrSales=await get("payment_type_id="+qr.id);assert.equal(qrSales.total,3);assert.ok(qrSales.sales.some(s=>s.id===refund.id));
  assert.equal((await get("payment_type_id="+riel.id)).total,0);
  assert.equal((await get("payment_type_id="+cash+"&status=open")).total,0);
  const scoped=new URLSearchParams({payment_type_id:cash,status:"paid",business_date:split.business_date,query:"Payment filter register",sort_by:"total_minor",sort_direction:"desc",page_size:"1"});
  const first=await get(scoped);scoped.set("page","2");const second=await get(scoped);
  assert.equal(first.total,2);assert.equal(first.has_more,true);assert.equal(second.has_more,false);assert.notEqual(first.sales[0].id,second.sales[0].id);
  assert.equal((await get("payment_type_id="+foreignCash)).total,0);
  assert.equal((await get("payment_type_id="+cash,200,other.token)).total,0);
  await get("payment_type_id=%27invalid",400);
  let options=await adminWrite("/sales/filter-options","GET",undefined,200,f.token);
  assert.ok(options.payment_types.some(p=>p.id===cash&&p.currency==="USD"));assert.ok(options.payment_types.some(p=>p.id===qr.id));
  assert.equal(options.payment_types.some(p=>p.id===foreignCash),false);
  await prepare("UPDATE pos_payment_types SET name='Renamed QR' WHERE business_id=? AND id=?",f.business,qr.id).run();
  options=await adminWrite("/sales/filter-options","GET",undefined,200,f.token);
  assert.equal(options.payment_types.find(p=>p.id===qr.id).name,"Renamed QR");assert.equal(options.payment_types.filter(p=>p.id===qr.id).length,1);
  await prepare("DELETE FROM pos_payment_types WHERE business_id=? AND id=?",f.business,qr.id).run();
  options=await adminWrite("/sales/filter-options","GET",undefined,200,f.token);
  assert.equal(options.payment_types.find(p=>p.id===qr.id).name,"QR USD");assert.equal(options.payment_types.filter(p=>p.id===qr.id).length,1);
  assert.equal((await get("payment_type_id="+qr.id)).total,3);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"posPaymentTypes\"]' WHERE id=?",f.business).run();
  await adminWrite("/sales/filter-options","GET",undefined,200,f.token);
});


test("Admin Sale detail returns saved items, payments and corrections without embedded receipts",async()=>{
  const f=await saleTypeFixture("admin-sale-detail");const profile=await f.profile("Details register"),native=await start(profile,f.discovery);
  let bill=await write(native,"/sales",{lines:[f.line],note:"Customer note",bill_discount:{amount_minor:10,note:"Manager approval"}});
  bill=await write(native,"/sales/"+bill.id+"/checkout",{revision:bill.revision,expected_total_minor:bill.total_minor,payments:[f.tender(bill.total_minor)]},200);
  const voidId=randomUUID();
  await db.batch([
    prepare("UPDATE sale_products SET modifiers_json=?,note='No ice',price_change_reason='Manager price',ordered_at='2026-12-01T01:00:00Z',ordered_by_name='Saved operator',order_session='detail-order-batch' WHERE sale_id=?",JSON.stringify([{id:"less-sugar",label_en:"Less sugar",label_km:"ស្ករតិច",price_minor:0}]),bill.id),
    prepare("INSERT INTO sale_products(id,sale_id,line_number,product_id,product_name,price_list_id,modifiers_json,quantity,unit_price_minor,subtotal_minor,tax_minor,total_minor,status,void_reason,line_key) VALUES (?,?,99,?,'Voided coffee',?,'[]',1,100,100,0,100,'void','Customer changed mind','voided-detail')",voidId,bill.id,f.product,f.business+"_normal"),
  ]);
  const get=()=>adminWrite("/sales/"+bill.id,"GET",undefined,200,f.token);
  let detail=await get();assert.equal(detail.sale.id,bill.id);assert.equal(detail.sale.profile_name,"Details register");assert.equal(detail.sale.branch_name,"Sale types");assert.equal(detail.sale.timezone,"Asia/Phnom_Penh");
  assert.equal(detail.sale.bill_discount_note,"Manager approval");assert.equal(detail.sale.bill_discount_amount_minor,10);assert.equal(detail.lines.length,1);assert.equal(detail.lines[0].note,"No ice");assert.equal(detail.lines[0].ordered_by_name,"Saved operator");assert.equal(detail.lines[0].order_session,"detail-order-batch");assert.ok(detail.sale.updated_by_name);assert.equal(detail.lines[0].price_list_name,"Normal Rate");assert.equal(detail.lines[0].modifiers[0].label_en,"Less sugar");
  assert.equal(detail.voided_lines[0].id,voidId);assert.equal(detail.voided_lines[0].void_reason,"Customer changed mind");assert.equal(detail.payments.length,1);assert.equal(detail.previous_payments.length,0);
  assert.equal("receipt_json" in detail.sale,false);assert.equal("receipt" in detail.sale,false);assert.equal("modifiers_json" in detail.lines[0],false);
  bill=await write(native,"/sales/"+bill.id+"/reopen",{revision:bill.revision,reason:"Correct bill"},200);
  detail=await get();assert.equal(detail.payments.length,0);assert.equal(detail.previous_payments.length,1);assert.equal(detail.reopens.length,1);assert.equal(detail.reopens[0].reason,"Correct bill");assert.ok(detail.reopens[0].reopened_by_name);
  bill=await write(native,"/sales/"+bill.id+"/checkout",{revision:bill.revision,expected_total_minor:bill.total_minor,payments:[f.tender(bill.total_minor)]},200);
  const reversal=await write(native,"/sales/"+bill.id+"/reverse",{reason:"Void closed bill"});
  detail=await get();assert.equal(detail.payments.length,1);assert.equal(detail.previous_payments.length,1);assert.ok(detail.related_sales.some(s=>s.id===reversal.id&&s.relationship==="reversal"));
  const refund=await adminWrite("/sales/"+reversal.id,"GET",undefined,200,f.token);assert.equal(refund.sale.total_minor,-bill.total_minor);assert.ok(refund.related_sales.some(s=>s.id===bill.id&&s.relationship==="original"));
  await prepare("DELETE FROM products WHERE business_id=? AND id=?",f.business,f.product).run();assert.equal((await get()).lines[0].product_name,"Coffee");
});

test('Sale reports expose independent endpoints with closed sales, payments and both void event types', async () => {
  const f = await saleTypeFixture('sale-reports');
  const profile = await f.profile('Reports register');
  const kinds = ['sale-transaction','hourly-sale-summary','top-sale','payment-type-breakdown','void-sale'];
  const get = (kind, suffix = '', expected = 200, token = f.token) => adminWrite(`/reports/${kind}?from=2026-11-01&to=2026-11-30${suffix}`, 'GET', undefined, expected, token);
  const insert = (table, data) => prepare(`INSERT INTO ${table}(${Object.keys(data).join(',')}) VALUES (${Object.keys(data).map(() => '?').join(',')})`, ...Object.values(data)).run();
  async function bill(id, status, subtotal, tax, extra = {}) {
    await insert('sales', { id, business_id:f.business, branch_id:f.branch, profile_id:profile.id, document_number:id,
      status, business_date:'2026-11-01', currency:'USD', secondary_exchange_rate:'4000', tax_mode:'exclusive', tax_rate_bps:2000,
      subtotal_minor:subtotal, discount_minor:0, tax_minor:tax, total_minor:subtotal+tax, guest_cover:2,
      customer_id:'guest',customer_name:'Guest',receipt_json:'{}',created_at:'2026-11-01T01:00:00Z',updated_at:'2026-11-01T05:00:00Z',
      settled_at:status==='paid'?'2026-11-01T05:00:00Z':null,created_by:f.owner,updated_by:f.owner,settled_by:f.owner,...extra });
  }
  async function line(id, sale, subtotal, tax, extra = {}) {
    await insert('sale_products', { id,sale_id:sale,line_number:Number(id.slice(-1))||1,product_id:f.product,product_name:'Coffee',category_id:'drinks',category_name:'Drinks',
      revenue_group:'general',quantity:1,unit_price_minor:Math.abs(subtotal),price_list_id:'normal',modifiers_json:'[]',subtotal_minor:subtotal,discount_minor:0,tax_minor:tax,total_minor:subtotal+tax,allow_discount:1,...extra });
  }
  await bill('sr-paid','paid',1000,200);
  await line('sr-line1','sr-paid',600,120); await line('sr-line2','sr-paid',400,80,{revenue_group:'other',product_id:'other-product',product_name:'Tea'});
  await bill('sr-khr','paid',4000,400,{currency:'KHR',secondary_exchange_rate:'0.00025'}); await line('sr-khr1','sr-khr',4000,400);
  await bill('sr-refund','paid',-4000,-400,{currency:'KHR',secondary_exchange_rate:'0.00025',reverses_sale_id:'sr-khr'}); await line('sr-refund1','sr-refund',-4000,-400,{quantity:-1});
  await bill('sr-cancelled','cancelled',200,0,{reason:'Customer left'}); await line('sr-cancelled1','sr-cancelled',200,0);
  await line('sr-cancelled2','sr-cancelled',50,0,{status:'void',void_reason:'Mistake'});
  await line('sr-paid3','sr-paid',20,0,{status:'void',void_reason:'Changed order'});
  await bill('sr-open','submitted',70,0); await line('sr-open1','sr-open',70,0,{status:'void',void_reason:'No stock'});
  let paymentNumber = 0;
  const pay = (sale, type, amount, entry = 'tender', currency = 'USD') => insert('sale_payments', {id:'sr-pay-'+(++paymentNumber),sale_id:sale,line_number:paymentNumber,payment_type_id:type,payment_type_name:type,payment_kind:type==='Cash'?'cash':'qr',currency,entry_type:entry,amount_minor:amount});
  await pay('sr-paid','Cash',700); await pay('sr-paid','QR',600); await pay('sr-paid','Cash',-100,'change');
  await pay('sr-khr','Cash',4400,'tender','KHR'); await pay('sr-refund','Cash',-4400,'reversal','KHR');
  // Reopened payment history never appears in collections.
  await pay('sr-paid','Old',999); await prepare("UPDATE sale_payments SET cancelled_at_revision=2 WHERE payment_type_id='Old' AND sale_id='sr-paid'").run();
  for (const kind of kinds) {
    const report = await get(kind);
    assert.equal(report.meta.report_kind,kind);
    assert.equal((await get(kind,'',200,admin)).summary.total_minor,0,'tenant isolation');
    const options = await adminWrite(`/reports/${kind}/options`,'GET',undefined,200,f.token);
    assert.ok(options.profiles.some(row => row.id===profile.id));
    await get(kind,'&sort_by=unknown',400); await get(kind,'&page_size=999',400);
    await status(await request(setup+`/reports/${kind}`,null),401);
  }
  const transactions=await get('sale-transaction','&sort_by=label&sort_dir=asc');
  assert.equal(transactions.rows.length,3); assert.equal(transactions.summary.total_minor,1200);
  assert.equal(transactions.summary.bills,2); assert.equal(transactions.summary.quantity,2);
  assert.ok(!transactions.columns.some(column => column.key === 'bills'));
  assert.ok(transactions.rows.every(row=>row.closed_at));
  assert.equal((await get('sale-transaction','&status=open')).summary.total_minor,1200);
  const filtered=await get('sale-transaction','&revenue_group=other');
  assert.equal(filtered.rows.length,1); assert.equal(filtered.summary.total_minor,480); assert.equal(filtered.summary.quantity,1);
  const hourly=await get('hourly-sale-summary','&page_size=100');
  assert.equal(hourly.rows.length,24); assert.equal(hourly.rows.find(row=>row.id==='12:00').total_minor,1200);
  assert.equal(hourly.chart_rows.length,24); assert.equal(hourly.rows[0].label,'00:00');
  const hourlyPage=await get('hourly-sale-summary','&page_size=10&page=2');
  assert.equal(hourlyPage.rows.length,10); assert.equal(hourlyPage.pagination.total,24);
  assert.equal(hourlyPage.chart_rows.length,24); assert.deepEqual(hourlyPage.summary,hourly.summary);
  assert.equal((await get('hourly-sale-summary','&page_size=10&output=print')).rows.length,24);
  const top=await get('top-sale'); assert.equal(top.rows[0].label,'Coffee'); assert.equal(top.rows[0].total_minor,720);
  assert.equal(top.rows[1].total_minor,480); assert.equal(top.chart_interval,'product');
  const payment=await get('payment-type-breakdown');
  assert.equal(payment.rows.length,2); assert.equal(payment.summary.total_minor,1200); assert.equal(payment.summary.quantity,4);
  assert.equal(payment.summary.gross_minor,1310); assert.equal(payment.summary.discount_minor,110);
  assert.equal(payment.rows.find(row=>row.label==='Cash').total_minor,600); assert.equal(payment.rows.find(row=>row.label==='QR').total_minor,600);
  assert.equal((await get('payment-type-breakdown','&payment_type_id=QR')).summary.total_minor,600);
  const allocated=await get('payment-type-breakdown','&revenue_group=other');
  assert.equal(allocated.summary.total_minor,480); assert.equal(allocated.rows.find(row=>row.label==='Cash').total_minor,240);
  assert.equal((await get('payment-type-breakdown','&revenue_group=other&payment_type_id=QR')).summary.total_minor,240);
  const refund=await get('payment-type-breakdown','&revenue_group=general&reversals=only');
  assert.equal(refund.summary.total_minor,-110); assert.equal(refund.summary.discount_minor,110);
  const voids=await get('void-sale');
  assert.equal(voids.rows.length,4); assert.equal(voids.summary.total_minor,340); assert.equal(voids.summary.bills,3);
  assert.equal(voids.rows.filter(row=>row.event_type==='cancelled_bill').length,1);
  assert.equal(voids.rows.filter(row=>row.event_type==='voided_item').length,3);
  assert.ok(voids.rows.some(row=>row.reason==='No stock'));
  assert.equal(voids.chart.reduce((sum,row)=>sum+row.total_minor,0),340);
  const printed=await get('void-sale','&output=print'); assert.deepEqual(printed.rows,voids.rows);
  const exportRows=await get('sale-transaction','&output=export&sort_by=label&sort_dir=asc'); assert.deepEqual(exportRows.rows,transactions.rows);
  for (const [kind,page] of [['sale-transaction','saleTransactionReport'],['hourly-sale-summary','hourlySaleSummary'],['top-sale','topSaleReport'],['payment-type-breakdown','paymentTypeBreakdown'],['void-sale','voidSaleReport']]) {
    await prepare('UPDATE businesses SET disabled_control_pages_json=? WHERE id=?',JSON.stringify([page]),f.business).run();
    await get(kind,'',403); await adminWrite(`/reports/${kind}/options`,'GET',undefined,403,f.token);
    await get('sale-summary');
  }
});

test('Top Sale ranks products, categories and serve tables with consistent Top N pages and snapshots', async () => {
  const f = await saleTypeFixture('top-sale-ranking');
  const profile = await f.profile('Ranking counter');
  const insert = (table, data) => prepare(`INSERT INTO ${table}(${Object.keys(data).join(',')}) VALUES (${Object.keys(data).map(() => '?').join(',')})`, ...Object.values(data)).run();
  const get = (suffix = '', expected = 200, token = f.token) => adminWrite('/reports/top-sale?from=2026-11-01&to=2026-11-30' + suffix, 'GET', undefined, expected, token);
  await insert('table_groups', {id:'rank-floor',business_id:f.business,branch_id:f.branch,name:'Ranking floor'});
  for (let index=0; index<3; index++) await insert('restaurant_tables', {id:'rank-table-'+index,business_id:f.business,branch_id:f.branch,group_id:'rank-floor',code:'T'+index,label:'Table '+index,public_token:randomUUID()});
  for (let index=1; index<=22; index++) {
    const id='rank-sale-'+String(index).padStart(2,'0'), table=index===22?null:'rank-table-'+index%3;
    await insert('sales', {id,business_id:f.business,branch_id:f.branch,profile_id:profile.id,status:'paid',business_date:'2026-11-01',currency:'USD',secondary_exchange_rate:'4000',tax_mode:'exclusive',tax_rate_bps:0,
      subtotal_minor:index*100,discount_minor:0,tax_minor:0,total_minor:index*100,guest_cover:1,table_id:table,table_label:table?'Table '+index%3:null,customer_id:'rank-guest',customer_name:'Guest',receipt_json:'{}',
      created_at:'2026-11-01T01:00:00Z',updated_at:'2026-11-01T05:00:00Z',settled_at:'2026-11-01T05:00:00Z',created_by:f.owner,updated_by:f.owner});
    await insert('sale_products', {id:'rank-line-'+index,sale_id:id,line_number:1,product_id:'rank-product-'+index,product_name:'Product '+index,category_id:'rank-category-'+index%2,category_name:'Category '+index%2,revenue_group:'general',quantity:index,unit_price_minor:100,price_list_id:'normal',modifiers_json:'[]',subtotal_minor:index*100,discount_minor:0,tax_minor:0,total_minor:index*100,allow_discount:1});
  }
  const ten=await get();
  assert.equal(ten.meta.group_by,'product'); assert.equal(ten.meta.top_limit,10);
  assert.equal(ten.rows.length,10); assert.equal(ten.pagination.total,10); assert.equal(ten.chart_rows.length,10);
  assert.equal(ten.rows[0].label,'Product 22'); assert.equal(ten.rows[9].label,'Product 13');
  assert.equal(ten.rows.reduce((sum,row)=>sum+row.total_minor,0),17500);
  assert.equal(ten.summary.bills,22); assert.equal(ten.summary.total_minor,25300,'KPIs cover all matching sales');
  assert.equal(ten.rows[0].contribution,2200/25300);
  assert.equal(ten.rows[9].cumulative_contribution,17500/25300);
  const low = await get('&view=low');
  assert.equal(low.meta.view,'low'); assert.equal(low.rows[0].label,'Product 1'); assert.equal(low.rows[9].label,'Product 10');
  assert.equal(low.sort.direction,'asc'); assert.equal(low.summary.total_minor,25300);
  const first=await get('&top_limit=20&page_size=10'), second=await get('&top_limit=20&page_size=10&page=2');
  assert.equal(first.rows.length,10); assert.equal(second.rows.length,10); assert.equal(second.pagination.total,20);
  assert.equal(first.chart_rows.length,20); assert.equal(second.chart_rows.length,20);
  assert.equal(second.rows[0].cumulative_contribution,first.chart_rows[10].cumulative_contribution);
  for (const output of ['print','export']) {
    const snapshot=await get('&top_limit=20&output='+output);
    assert.equal(snapshot.meta.top_limit,20); assert.deepEqual(snapshot.rows,[...first.rows,...second.rows]);
    assert.deepEqual(snapshot.chart_rows,first.chart_rows); assert.deepEqual(snapshot.summary,first.summary);
  }
  for (const limit of [50,100]) assert.equal((await get('&top_limit='+limit)).pagination.total,22);
  const quantity=await get('&sort_by=quantity'); assert.equal(quantity.rows[0].quantity,22); assert.equal(quantity.rows.length,10);
  const categories=await get('&group_by=category&top_limit=20');
  assert.equal(categories.meta.group_by,'category'); assert.equal(categories.chart_interval,'category'); assert.equal(categories.rows.length,2);
  assert.equal(categories.rows.reduce((sum,row)=>sum+row.total_minor,0),25300);
  const tables=await get('&group_by=table');
  assert.equal(tables.meta.group_by,'table'); assert.equal(tables.chart_interval,'table'); assert.equal(tables.rows.length,3);
  assert.ok(tables.rows.every(row=>row.id.startsWith('rank-table-')));
  assert.equal(tables.summary.bills,21); assert.equal(tables.summary.total_minor,23100);
  assert.equal(tables.rows.reduce((sum,row)=>sum+row.total_minor,0),23100);
  assert.equal((await get('&group_by=table&table_id=rank-table-1')).rows.length,1);
  assert.equal((await get('&group_by=category&profile_id=missing')).rows.length,0);
  assert.equal((await get('&top_limit=20',200,admin)).rows.length,0,'tenant isolation');
  for (const suffix of ['&top_limit=0','&top_limit=5','&top_limit=21','&top_limit=1000','&top_limit=abc','&group_by=date','&group_by=revenue_group']) await get(suffix,400);
});

test('Report improvements share currency snapshots, genuine void classification and eligible no-sales catalogs', async () => {
  const f = await saleTypeFixture('report-improvements');
  const profile = await f.profile('Report improvements', { catalog_mode: 'category', selected_ids: null });
  const insert = (table, data) => prepare(`INSERT INTO ${table}(${Object.keys(data).join(',')}) VALUES (${Object.keys(data).map(() => '?').join(',')})`, ...Object.values(data)).run();
  const get = (kind, suffix = '', expected = 200, token = f.token) => adminWrite(`/reports/${kind}?from=2026-11-01&to=2026-11-30${suffix}`, 'GET', undefined, expected, token);
  const bill = (id, status, amount, extra = {}) => insert('sales', { id,business_id:f.business,branch_id:f.branch,profile_id:profile.id,status,document_number:id,
    business_date:'2026-11-01',currency:'USD',secondary_exchange_rate:'4000',tax_mode:'disabled',tax_rate_bps:0,
    subtotal_minor:amount,discount_minor:0,tax_minor:0,total_minor:amount,guest_cover:2,customer_id:'improvement-customer',customer_name:'Customer',
    receipt_json:'{}',created_at:'2026-11-01T01:00:00Z',updated_at:'2026-11-01T05:00:00Z',settled_at:status==='paid'?'2026-11-01T05:00:00Z':null,
    created_by:f.owner,updated_by:f.owner,settled_by:f.owner,delivery_company:f.deliveryCompany.id,...extra });
  const item = (id, sale, amount, extra = {}) => insert('sale_products', { id,sale_id:sale,line_number:1,product_id:f.product,product_name:'Coffee',
    category_id:f.business+'_category',category_name:'Food',revenue_group:'general',quantity:1,unit_price_minor:Math.abs(amount),price_list_id:'normal',
    modifiers_json:'[]',subtotal_minor:amount,discount_minor:0,tax_minor:0,total_minor:amount,allow_discount:1,...extra });
  await bill('improve-paid','paid',1000,{currency_rounding_minor:1}); await item('improve-item','improve-paid',1000);
  await bill('improve-refund','paid',-1000,{reverses_sale_id:'improve-paid',currency_rounding_minor:-1}); await item('improve-refund-item','improve-refund',-1000,{quantity:-1});
  for (const [sale, type, currency, entry, amount] of [
    ['improve-paid','usd','USD','tender',601],['improve-paid','khr','KHR','tender',20000],['improve-paid','usd','USD','change',-100],
    ['improve-refund','usd','USD','reversal',-501],['improve-refund','khr','KHR','reversal',-20000],
  ]) await insert('sale_payments',{id:randomUUID(),sale_id:sale,line_number:entry==='change'?3:currency==='USD'?1:2,payment_type_id:type,payment_type_name:type,payment_kind:'cash',currency,entry_type:entry,amount_minor:amount});
  await insert('sale_payments',{id:'improve-old-payment',sale_id:'improve-paid',line_number:4,payment_type_id:'usd',payment_type_name:'USD',payment_kind:'cash',currency:'USD',entry_type:'tender',amount_minor:99999,cancelled_at_revision:2});
  for (const group of ['cashier','customer','delivery_company']) {
    const report = await get('sale-summary','&group_by='+group);
    assert.equal(report.meta.group_by,group); assert.equal(report.summary.bills,1); assert.equal(report.summary.total_minor,0);
    assert.equal(report.rows.length,1); assert.equal(report.rows[0].id,group==='cashier'?f.owner:group==='customer'?'improvement-customer':f.deliveryCompany.id);
    assert.ok(report.rows[0].label);
  }
  const currency = await get('payment-type-breakdown','&group_by=currency');
  assert.equal(currency.meta.group_by,'currency'); assert.equal(currency.rows.length,2);
  assert.equal(currency.summary.rounding_minor,0); assert.equal(currency.summary.total_minor,0); assert.equal(currency.summary.bills,1);
  assert.equal(currency.rows.find(row=>row.currency==='USD').tendered_minor,601);
  assert.equal(currency.rows.find(row=>row.currency==='USD').change_minor,100);
  assert.equal(currency.rows.find(row=>row.currency==='KHR').refund_minor,20000);
  assert.ok(currency.rows.every(row=>row.native_net_minor===0));
  const reversed = await get('payment-type-breakdown','&group_by=currency&reversals=only&payment_type_id=khr');
  assert.equal(reversed.summary.rounding_minor,-1); assert.equal(reversed.summary.total_minor,-500);
  for (const output of ['print','export']) assert.deepEqual((await get('payment-type-breakdown','&group_by=currency&output='+output)).rows,currency.rows);
  await prepare("UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.revenue_groups',json(?)) WHERE id=?",JSON.stringify([{id:'general',name:'General',enabled:true},{id:'other',name:'Other',enabled:true}]),f.business).run();
  for (let index=0;index<23;index++) await insert('products',{id:'never-sold-'+index,business_id:f.business,category_id:f.business+'_category',name:'Never sold '+index,slug:'never-sold-'+index,price_cents:100,is_available:index===22?0:1,allow_sale:index===19?0:1,revenue_group:index===21?'other':'general',portions_json:index===20?'[{"branchId":"other-branch"}]':'[]'});
  await insert('categories',{id:'improve-inactive-category',business_id:f.business,name:'Inactive',slug:'inactive',is_active:0});
  await insert('products',{id:'improve-inactive-category-product',business_id:f.business,category_id:'improve-inactive-category',name:'Unavailable category product',slug:'inactive-category-product',price_cents:100});
  const noSales = await get('top-sale','&view=no_sales&profile_id='+profile.id);
  assert.equal(noSales.meta.view,'no_sales'); assert.equal(noSales.meta.top_limit,undefined); assert.equal(noSales.pagination.total,21);
  assert.ok(noSales.rows.some(row=>row.id==='never-sold-22'),'unpublished products can still be sold in POS');
  assert.ok(!noSales.rows.some(row=>row.id==='never-sold-19'),'products with Allow sale disabled are outside the sell catalog');
  assert.ok(!noSales.rows.some(row=>row.id===f.product),'a fully refunded purchase still counts as sold');
  assert.ok(noSales.rows.every(row=>row.total_minor===0)); assert.equal(noSales.chart_rows.length,0);
  assert.equal((await get('top-sale','&view=no_sales&reversals=only')).pagination.total,21);
  assert.equal((await get('top-sale','&view=no_sales&revenue_group=general')).pagination.total,20);
  assert.equal((await get('top-sale','&view=no_sales&customer_id=other-customer')).pagination.total,22);
  assert.equal((await get('top-sale','&view=no_sales&profile_id=unknown')).pagination.total,0);
  assert.ok((await get('top-sale','&view=no_sales',200,admin)).rows.every(row=>row.id!==f.product&&!row.id.startsWith('never-sold-')),'no-sales catalog respects tenant isolation');
  const noSalesPage = await get('top-sale','&view=no_sales&page_size=10&page=2'); assert.equal(noSalesPage.rows.length,10); assert.equal(noSalesPage.pagination.total,21);
  for (const output of ['print','export']) assert.deepEqual((await get('top-sale','&view=no_sales&output='+output)).rows,noSales.rows);
  await get('top-sale','&view=no_sales&group_by=category',400); await get('top-sale','&view=bad',400);
  await get('payment-type-breakdown','&group_by=product',400); await get('top-sale','&sort_by=cumulative_contribution',400);
  await bill('improve-target','submitted',100);
  let index=0;
  for (const prefix of ['Merge bill into ','Merged back into ','Merged into ']) {
    const id='improve-merge-'+index;
    await bill(id,'cancelled',100,{reason:prefix+'improve-target'}); await item(id+'-line',id,100);
    if (index===0) await item('improve-real-void',id,50,{line_number:2,status:'void',void_reason:'Out of stock'});
    index++;
  }
  await bill('improve-cancel','cancelled',100,{reason:'Customer left'}); await item('improve-cancel-line','improve-cancel',100);
  await bill('improve-invalid-merge','cancelled',100,{reason:'Merged into missing-target'}); await item('improve-invalid-merge-line','improve-invalid-merge',100);
  await insert('branches',{id:'improve-other-branch',business_id:f.business,slug:'other',name:'Other'});
  await bill('improve-other-target','submitted',100,{branch_id:'improve-other-branch',profile_id:null});
  await bill('improve-foreign-merge','cancelled',100,{reason:'Merge bill into improve-other-target'}); await item('improve-foreign-merge-line','improve-foreign-merge',100);
  const voids = await get('void-sale'), operations = await get('void-sale','&view=operations');
  assert.equal(voids.meta.view,'voids'); assert.equal(voids.rows.length,4); assert.equal(voids.summary.total_minor,350);
  assert.ok(voids.rows.some(row=>row.event_type==='voided_item'));
  assert.equal(operations.meta.group_by,'operations'); assert.equal(operations.rows.length,3); assert.equal(operations.summary.total_minor,300);
  assert.ok(operations.rows.every(row=>row.event_type==='merged_bill'&&row.destination_bill==='improve-target'));
  for (const output of ['print','export']) assert.deepEqual((await get('void-sale','&view=operations&output='+output)).rows,operations.rows);
  await get('void-sale','&view=bad',400);
});

test('Sale Analytics pivot endpoint preserves financial scope, filters, snapshots and independent access', async () => {
  const f=await saleTypeFixture('sale-analytics'),profile=await f.profile('Analytics register');
  const bill='analytics-closed';
  await prepare(`INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,discount_minor,tax_minor,total_minor,guest_cover,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by)
    VALUES (?,?,?,?,'paid','2026-11-15','USD','4000','exclusive',1000,1000,100,90,990,4,'guest','Guest','{}','2026-11-15T05:00:00Z','2026-11-15T05:00:00Z',?,?)`,bill,f.business,f.branch,profile.id,f.owner,f.owner).run();
  let lineNumber=0;
  for(const [id,category,revenue,amount,state] of [['a','food','general',600,'paid'],['b','drinks','other',400,'paid'],['void','food','general',9000,'void']]) {
    await prepare(`INSERT INTO sale_products(id,sale_id,line_number,product_id,product_name,revenue_group,category_id,category_name,quantity,unit_price_minor,price_list_id,modifiers_json,subtotal_minor,discount_minor,tax_minor,total_minor,allow_discount,status)
      VALUES (?,?,?,?,?,?, ?,?,1,?,'normal','[]',?,0,0,?,1,?)`,'analytics-'+id,bill,++lineNumber,f.product,id,revenue,category,category,amount,amount,amount,state).run();
  }
  await prepare(`INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,discount_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by)
    SELECT 'analytics-open',business_id,branch_id,profile_id,'open',business_date,currency,secondary_exchange_rate,tax_mode,tax_rate_bps,subtotal_minor,discount_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by FROM sales WHERE id=?`,bill).run();
  const base={filters:{from:'2026-11-01',to:'2026-11-30'},layout:{rows:['category'],columns:['date'],measures:['bills','total_minor'],mode:'subcolumns',rowTotals:true,columnTotals:true},expansion:{rows:[],columns:[],allRows:false,allColumns:false},sort:{target:'label',measure:'total_minor',columnKey:'',direction:'asc'},rowPage:1,columnPage:3,rowPageSize:25,columnPageSize:6};
  const query=(change={},expected=200,token=f.token)=>adminWrite('/reports/sale-analytics/query','POST',{...base,...change},expected,token);
  const pivot=await query(),summary=await adminWrite('/reports/sale-summary?from=2026-11-01&to=2026-11-30','GET',undefined,200,f.token);
  for(const m of ['bills','quantity','guest_cover','gross_minor','discount_minor','tax_minor','total_minor'])assert.equal(pivot.summary[m],summary.summary[m],m);
  assert.equal(pivot.summary.bills,1);assert.equal(pivot.summary.quantity,2);assert.equal(pivot.summary.guest_cover,4);assert.equal(pivot.rows.length,2);
  assert.equal(pivot.pagination.columns.total,30);assert.equal(pivot.columns[2].path[0].id,'2026-11-15');
  assert.equal(pivot.rows.reduce((n,r)=>n+r.totals.guest_cover,0),8);
  const printed=await query({output:'print'}),exported=await query({output:'export'});
  assert.equal(printed.columns.length,30);assert.deepEqual(printed.cells,exported.cells);assert.deepEqual(printed.summary,pivot.summary);
  assert.equal((await query({output:'print',layout:{...base.layout,measures:['bills']}})).sort.measure,'total_minor','hiding a printed measure must preserve the applied sort');
  assert.equal((await query({output:'print',currentColumnsOnly:true})).columns.length,6);
  const matched=await query({filters:{...base.filters,revenue_group:'other'}});assert.equal(matched.rows.length,1);assert.equal(matched.summary.total_minor,396);assert.equal(matched.summary.quantity,1);
  for(const filters of [{branch_id:'missing'},{profile_id:'missing'},{customer_id:'missing'},{working_day_id:'missing'},{shift_id:'missing'},{sale_type:'missing'},{payment_type_id:'missing'},{revenue_group:'missing'},{table_id:'missing'},{table_group_id:'missing'}])assert.equal((await query({filters:{...base.filters,...filters}})).summary.bills,0);
  assert.equal((await query({},200,admin)).summary.bills,0);
  await query({layout:{...base.layout,columns:['category']}},400);await query({rowPageSize:1000},400);await query({filters:{from:'2026-02-30',to:'2026-03-01'}},400);
  await status(await request(setup+'/reports/sale-analytics/query',null,'POST',base),401);
  const options=await adminWrite('/reports/sale-analytics/options','GET',undefined,200,f.token);assert.ok(options.profiles.some(p=>p.id===profile.id));
  await prepare("INSERT INTO subscription_plans(id,code,name,pos_enabled) VALUES ('analytics-test-plan','analytics-test-plan','Analytics test',1)").run();
  await prepare("INSERT INTO business_subscriptions(id,business_id,plan_id,status,current_period_end_at) VALUES (?,?,'analytics-test-plan','active','2000-01-01T00:00:00Z') ON CONFLICT(business_id) DO UPDATE SET plan_id=excluded.plan_id,current_period_end_at=excluded.current_period_end_at",'analytics-read-only',f.business).run();
  await query();await adminWrite('/reports/sale-analytics/options','GET',undefined,200,f.token);
  await adminWrite('/profiles','POST',{},402,f.token);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"saleSummaryReport\",\"salesList\"]' WHERE id=?",f.business).run();await query();
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"saleAnalyticsReport\"]' WHERE id=?",f.business).run();await query({},403);await adminWrite('/reports/sale-analytics/options','GET',undefined,403,f.token);
});

test('Sale Summary report reconciles all dimensions, pages, filters and access', async () => {
  const f = await saleTypeFixture('sale-summary');
  const profile = await f.profile('Summary register');
  const base = '/reports/sale-summary?from=2026-11-01&to=2026-11-30';
  const get = (suffix = '', expected = 200, token = f.token) => adminWrite(base + suffix, 'GET', undefined, expected, token);
  async function insert(table, data) {
    await prepare(`INSERT INTO ${table}(${Object.keys(data).join(',')}) VALUES (${Object.keys(data).map(() => '?').join(',')})`, ...Object.values(data)).run();
  }
  for (let index = 1; index <= 12; index++) {
    const date = `2026-11-${String(index).padStart(2, '0')}`;
    await insert('sales', { id: 'summary-' + index, business_id: f.business, branch_id: f.branch, profile_id: profile.id,
      sale_type: index === 12 ? 'take_away' : 'dine_in',
      status: 'paid', business_date: date, currency: index === 12 ? 'KHR' : 'USD', secondary_exchange_rate: index === 12 ? '0.00025' : '4000',
      tax_mode: 'exclusive', tax_rate_bps: 1000, subtotal_minor: index === 12 ? 4000 : 100, discount_minor: 0, tax_minor: index === 12 ? 400 : 10, total_minor: index === 12 ? 4400 : 110,
      guest_cover: index === 1 ? 2 : null,
      customer_id: index === 1 ? 'vip' : 'walk-in', customer_name: 'Guest', receipt_json: '{}',
      created_at: date + 'T05:00:00Z', updated_at: date + 'T05:00:00Z', created_by: f.owner, updated_by: f.owner });
    await insert('sale_products', { id: 'summary-line-' + index, sale_id: 'summary-' + index, line_number: 1, product_id: f.product,
      product_name: 'Coffee', revenue_group: index === 12 ? 'other' : 'general', category_id: 'drinks', category_name: 'Drinks', quantity: 1, unit_price_minor: index === 12 ? 4000 : 100,
      price_list_id: 'normal', modifiers_json: '[]', subtotal_minor: index === 12 ? 4000 : 100, discount_minor: 0,
      tax_minor: 0, total_minor: index === 12 ? 4000 : 100, allow_discount: 1 });
  }
  // Non-closed bills have real amounts and lines, but must not contribute to any report section.
  for (const state of ['open', 'submitted', 'bill_requested', 'cancelled', 'reopened']) {
    const id = 'summary-' + state;
    await prepare(`INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,
      tax_mode,tax_rate_bps,subtotal_minor,discount_minor,tax_minor,total_minor,guest_cover,
      customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by)
      SELECT ?,business_id,branch_id,profile_id,?,business_date,currency,secondary_exchange_rate,
        tax_mode,tax_rate_bps,subtotal_minor,discount_minor,tax_minor,total_minor,guest_cover,
        customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by FROM sales WHERE id='summary-1'`,
      id, state === 'reopened' ? 'paid' : state).run();
    await prepare(`INSERT INTO sale_products(id,sale_id,line_number,product_id,product_name,price_list_id,modifiers_json,
      quantity,unit_price_minor,subtotal_minor,discount_minor,tax_minor,total_minor,allow_discount)
      SELECT ?,?,line_number,product_id,product_name,price_list_id,modifiers_json,
        quantity,unit_price_minor,subtotal_minor,discount_minor,tax_minor,total_minor,allow_discount
      FROM sale_products WHERE sale_id='summary-1'`, id + '-line', id).run();
    if (state === 'reopened') await prepare("UPDATE sales SET status='open',revision=revision+1 WHERE id=?", id).run();
  }
  const report = await get();
  for (const index of [1, 2]) {
    await insert('working_days', { id: 'summary-day-' + index, business_id: f.business, branch_id: f.branch,
      business_date: '2026-11-0' + index, timezone: 'Asia/Phnom_Penh', opened_at: '2026-11-0' + index + 'T01:00:00Z',
      opened_by: f.owner, closed_at: '2026-11-0' + index + 'T12:00:00Z', closed_by: f.owner, document_number: 'WD-' + index });
    await insert('cashier_shifts', { id: 'summary-shift-' + index, business_id: f.business, branch_id: f.branch,
      profile_id: profile.id, working_day_id: 'summary-day-' + index, opened_at: '2026-11-0' + index + 'T01:00:00Z',
      opened_by: f.owner, closed_at: '2026-11-0' + index + 'T12:00:00Z', closed_by: f.owner,
      payment_types_json: '[]', business_date: '2026-11-0' + index, document_number: 'CS-' + index });
    await prepare('UPDATE sales SET working_day_id=?,shift_id=? WHERE id=?', 'summary-day-' + index, 'summary-shift-' + index, 'summary-' + index).run();
  }
  const byDay = await get('&working_day_id=summary-day-1');
  assert.equal(byDay.summary.bills, 1); assert.equal(byDay.summary.total_minor, 110);
  assert.equal(byDay.meta.filters.working_day_id, 'summary-day-1');
  const byShift = await get('&shift_id=summary-shift-2');
  assert.equal(byShift.summary.bills, 1); assert.equal(byShift.summary.total_minor, 110);
  assert.equal(byShift.meta.filters.shift_id, 'summary-shift-2');
  assert.equal((await get('&working_day_id=summary-day-1&shift_id=summary-shift-2')).summary.bills, 0);
  assert.equal((await get('&working_day_id=missing')).summary.bills, 0);
  assert.equal((await get('&shift_id=missing')).summary.bills, 0);
  assert.equal(report.summary.net_minor, 1200); assert.equal(report.summary.bills, 12); assert.equal(report.summary.quantity, 12);
  assert.equal(report.summary.guest_cover, 2); assert.equal(report.summary.tax_minor, 120); assert.equal(report.summary.total_minor, 1320);
  assert.equal(report.summary.average_minor, 100); assert.equal(report.chart.length, 30);
  assert.equal(report.chart.reduce((sum, day) => sum + day.net_minor, 0), 1200);
  assert.equal(report.chart.reduce((sum, day) => sum + day.bills, 0), 12);
  for (const key of ['quantity','guest_cover','gross_minor','discount_minor','tax_minor','total_minor']) assert.equal(report.chart.reduce((sum, day) => sum + day[key], 0), report.summary[key], key);
  const multiYear = await adminWrite('/reports/sale-summary?from=2025-01-01&to=2027-01-01', 'GET', undefined, 200, f.token);
  assert.equal(multiYear.chart.length, 731);
  assert.equal(multiYear.summary.net_minor, report.summary.net_minor);
  await adminWrite('/reports/sale-summary?from=2010-01-01&to=2027-01-01', 'GET', undefined, 400, f.token);
  assert.equal((await get('&status=open')).summary.bills, 12, 'query parameters cannot widen the closed-only scope');
  for (const group of ['category', 'product', 'date', 'month', 'year', 'table_group', 'table', 'pos_profile', 'revenue_group', 'sale_type']) {
    const result = await get('&group_by=' + group);
    assert.equal(result.rows.reduce((sum, row) => sum + row.net_minor, 0), 1200, group);
    assert.equal(result.meta.group_by, group);
    assert.equal(result.summary.guest_cover, 2); assert.equal(result.summary.tax_minor, 120); assert.equal(result.summary.total_minor, 1320);
  }
  const first = await get('&group_by=date&page_size=10&sort_by=label&sort_dir=asc');
  const second = await get('&group_by=date&page_size=10&page=2&sort_by=label&sort_dir=asc');
  assert.equal(first.rows.length, 10); assert.equal(second.rows.length, 2); assert.equal(second.pagination.total, 12);
  assert.equal(first.rows[0].label, '2026-11-01'); assert.equal(second.rows[0].label, '2026-11-11');
  const printed = await get('&group_by=date&page_size=10&page=2&sort_by=label&sort_dir=asc&output=print');
  assert.deepEqual(printed.rows, [...first.rows, ...second.rows]);
  assert.equal(printed.pagination.pages, 1); assert.equal(printed.pagination.page, 1);
  assert.equal(printed.pagination.page_size, 12); assert.deepEqual(printed.summary, first.summary);
  assert.deepEqual(printed.chart, first.chart);
  const excel = await get('&group_by=date&page_size=10&page=2&sort_by=label&sort_dir=asc&output=export');
  assert.deepEqual(excel.rows, printed.rows); assert.deepEqual(excel.summary, printed.summary);
  assert.equal((await get('&output=print&customer_id=vip')).summary.bills, 1);
  assert.equal((await get('&output=print&status=open')).summary.bills, 12);
  assert.equal((await get('&output=print', 200, admin)).rows.length, 0);
  await get('&output=unknown', 400);
  assert.equal(first.summary.net_minor, second.summary.net_minor);
  assert.equal(first.summary.total_minor, second.summary.total_minor);
  for (const column of report.columns) assert.equal((await get('&sort_by=' + column.key)).sort.by, column.key);
  assert.ok(!report.columns.some(column => column.key === 'average_minor'));
  assert.ok(report.columns.some(column => column.key === 'guest_cover'));
  assert.ok(report.columns.some(column => column.key === 'tax_minor'));
  assert.deepEqual(report.columns.map(column => column.key), ['label','bills','quantity','guest_cover','gross_minor','discount_minor','tax_minor','total_minor']);
  assert.equal(report.rows.reduce((sum, row) => sum + row.total_minor, 0), report.summary.total_minor);
  assert.equal(report.rows.reduce((sum, row) => sum + row.tax_minor, 0), report.summary.tax_minor);
  assert.equal(report.rows[0].guest_cover, 2);
  assert.equal((await get('&customer_id=vip')).summary.net_minor, 100);
  const saleTypes = await get('&group_by=sale_type');
  assert.equal(saleTypes.rows.find(row => row.id === 'dine_in').label, 'Dine In');
  assert.equal(saleTypes.rows.find(row => row.id === 'dine_in').bills, 11);
  const takeAway = await get('&group_by=sale_type&sale_type=take_away');
  assert.equal(takeAway.rows.length, 1); assert.equal(takeAway.rows[0].label, 'Take Away');
  assert.equal(takeAway.summary.bills, 1); assert.equal(takeAway.summary.total_minor, 110);
  assert.equal((await get('&sale_type=delivery')).summary.bills, 0);
  const vip = await get('&customer_id=vip');
  assert.equal(vip.summary.guest_cover, 2); assert.equal(vip.summary.tax_minor, 10); assert.equal(vip.summary.total_minor, 110);
  assert.equal((await get('&profile_id=missing')).summary.net_minor, 0);
  assert.equal((await get('&branch_id=missing')).rows.length, 0);
  assert.equal((await get('&reversals=only')).summary.net_minor, 0);
  await prepare("UPDATE sales SET discount_minor=20,total_minor=90 WHERE id='summary-1'").run();
  const discount = await get('&customer_id=vip');
  assert.equal(discount.summary.net_minor, 80); assert.equal(discount.rows[0].discount_minor, 20);
  // No matching lines must remain visible as an explicit adjustment, preserving totals.
  await prepare("DELETE FROM sale_products WHERE sale_id='summary-1'").run();
  const adjustment = await get('&customer_id=vip');
  assert.equal(adjustment.rows[0].id, '__adjustment'); assert.equal(adjustment.rows[0].net_minor, 80);
  assert.equal(adjustment.rows[0].tax_minor, 10); assert.equal(adjustment.rows[0].guest_cover, 2);
  for (const query of ['&group_by=bad', '&sort_by=bad', '&sort_dir=bad', '&page=0', '&page_size=1000', '&reversals=bad', '&from=2026-02-30']) {
    // Replace rather than duplicate the default from parameter.
    if (query.includes('from=')) await adminWrite('/reports/sale-summary?from=2026-02-30&to=2026-03-01', 'GET', undefined, 400, f.token);
    else await get(query, 400);
  }
  assert.equal((await get('', 200, admin)).summary.net_minor, 0);
  await status(await request(setup + base, null), 401);
  const options = await adminWrite('/reports/sale-summary/options', 'GET', undefined, 200, f.token);
  assert.ok(options.profiles.some(row => row.id === profile.id)); assert.ok(Array.isArray(options.table_groups));
  assert.ok(options.working_days.some(row => row.id === 'summary-day-1' && row.name.includes('WD-1') && row.branch_id === f.branch));
  assert.ok(options.cashier_shifts.some(row => row.id === 'summary-shift-2' && row.name.includes('CS-2') && row.working_day_id === 'summary-day-2' && row.profile_id === profile.id));
  const otherOptions = await adminWrite('/reports/sale-summary/options', 'GET', undefined, 200, admin);
  assert.ok(!otherOptions.working_days.some(row => row.id === 'summary-day-1'));
  assert.ok(!otherOptions.cashier_shifts.some(row => row.id === 'summary-shift-2'));
  assert.ok(options.sale_types.some(row => row.id === 'take_away' && row.name === 'Take Away'));
  assert.ok(options.revenue_groups.some(row => row.id === 'general' && row.name === 'General'));
  assert.ok(options.revenue_groups.some(row => row.id === 'other'));
  const byRevenue = await get('&group_by=revenue_group');
  assert.ok(byRevenue.rows.some(row => row.id === 'general' && row.label === 'General'));
  const filteredRevenue = await get('&revenue_group=other');
  assert.equal(filteredRevenue.summary.net_minor, 100); assert.equal(filteredRevenue.summary.bills, 1);
  assert.equal(filteredRevenue.summary.tax_minor, 10); assert.equal(filteredRevenue.summary.total_minor, 110);
  assert.equal((await get('&revenue_group=missing')).rows.length, 0);
  // A mixed bill contributes only the selected non-void items in every dimension.
  await prepare("UPDATE sale_products SET subtotal_minor=3000,unit_price_minor=3000,tax_minor=300,total_minor=3300 WHERE id='summary-line-12'").run();
  await prepare(`INSERT INTO sale_products(id,sale_id,line_number,product_id,product_name,revenue_group,price_list_id,modifiers_json,
    quantity,unit_price_minor,subtotal_minor,discount_minor,tax_minor,total_minor,allow_discount)
    SELECT 'summary-mixed-line',sale_id,2,product_id,'Other item','general',price_list_id,modifiers_json,
      1,1000,1000,0,100,1100,1 FROM sale_products WHERE id='summary-line-12'`).run();
  for (const group of ['product', 'revenue_group', 'date']) {
    const mixed = await get('&revenue_group=other&group_by=' + group);
    assert.equal(mixed.summary.net_minor, 75); assert.equal(mixed.summary.quantity, 1);
    assert.equal(mixed.summary.tax_minor, 8); assert.equal(mixed.summary.total_minor, 83);
    assert.equal(mixed.rows.reduce((sum, row) => sum + row.net_minor, 0), 75);
    assert.equal(mixed.rows.reduce((sum, row) => sum + row.tax_minor, 0), 8);
    assert.equal(mixed.rows.reduce((sum, row) => sum + row.total_minor, 0), 83);
    assert.equal(mixed.chart.reduce((sum, day) => sum + day.net_minor, 0), 75);
    for (const key of ['quantity','guest_cover','gross_minor','discount_minor','tax_minor','total_minor']) assert.equal(mixed.chart.reduce((sum, day) => sum + day[key], 0), mixed.summary[key], key);
  }
  await prepare("UPDATE sale_products SET status='void' WHERE id='summary-line-12'").run();
  assert.equal((await get('&revenue_group=other')).summary.bills, 0);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"salesList\",\"sellingOverview\"]' WHERE id=?", f.business).run();
  await get(); await adminWrite('/reports/sale-summary/options', 'GET', undefined, 200, f.token);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"saleSummaryReport\"]' WHERE id=?", f.business).run();
  await get('', 403); await adminWrite('/reports/sale-summary/options', 'GET', undefined, 403, f.token);
});

test("Admin Sale detail exposes a live, tenant-scoped booking link and defers private booking details",async()=>{
  const f=await saleTypeFixture("sale-booking-detail"),other=await saleTypeFixture("sale-booking-other");
  const profile=await f.profile("Booking detail register"),native=await start(profile,f.discovery);
  const bill=await write(native,"/sales",{lines:[f.line]});
  const detail=()=>adminWrite("/sales/"+bill.id,"GET",undefined,200,f.token);
  assert.equal((await detail()).booking,null);
  const bookingId="BK-718293A4B5C6D7E8",foreignId="BK-8192A3B4C5D6E7F8";
  async function seed(id,business,branch,saleId){
    await prepare(`INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,
      arrival_date,arrival_time,arrival_at,timezone,pax,children,guest_name,guest_phone,
      preference,preference_text,note,terms_version,terms_text,status,sale_id)
      VALUES (?,?,?,?,?,'2026-12-04','12:00','2026-12-04T05:00:00Z','Asia/Phnom_Penh',4,1,
      'Private Guest','012345678','','','Private booking request','1','Terms','checked_in',?)`,
      id,business,branch,randomUUID(),"hash",saleId).run();
  }
  await seed(bookingId,f.business,f.branch,bill.id);
  await seed(foreignId,other.business,other.branch,null);
  assert.deepEqual((await detail()).booking,{id:bookingId,status:"checked_in",arrivalDate:"2026-12-04",arrivalTime:"12:00",pax:4});
  const full=await status(await request("/api/admin/bookings/workspace/"+bookingId,f.token),200);
  assert.equal(full.booking.saleId,bill.id);assert.equal(full.booking.guestName,"Private Guest");
  await status(await request("/api/admin/bookings/workspace/"+bookingId,other.token),404);
  await adminWrite("/sales/"+bill.id,"GET",undefined,404,other.token);
  // Booking changes must remain visible even while the bill response is cached.
  await prepare("UPDATE bookings SET status='checked_out' WHERE id=?",bookingId).run();
  assert.equal((await detail()).booking.status,"checked_out");
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"bookings\"]' WHERE id=?",f.business).run();
  await status(await request("/api/admin/bookings/workspace/"+bookingId,f.token),403);
  assert.deepEqual(Object.keys((await detail()).booking).sort(),["arrivalDate","arrivalTime","id","pax","status"]);
  await prepare("UPDATE bookings SET sale_id=NULL WHERE id=?",bookingId).run();
  assert.equal((await detail()).booking,null);
});

test("Admin Sale detail enforces tenant, Sales page and support-session access",async()=>{
  const f=await saleTypeFixture("admin-sale-detail-access"),other=await saleTypeFixture("admin-sale-detail-other");
  const profile=await f.profile("Own detail register"),native=await start(profile,f.discovery),bill=await write(native,"/sales",{lines:[f.line]});
  await adminWrite("/sales/"+bill.id,"GET",undefined,404,other.token);
  await adminWrite("/sales/missing-sale","GET",undefined,404,f.token);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"sellingOverview\",\"posProfiles\"]' WHERE id=?",f.business).run();
  assert.equal((await adminWrite("/sales/"+bill.id,"GET",undefined,200,f.token)).sale.id,bill.id);
  const support=await supportSessionFor(f.business);assert.equal((await adminWrite("/sales/"+bill.id,"GET",undefined,200,support)).sale.id,bill.id);
  await adminWrite("/sales/"+bill.id,"POST",{},404,f.token);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"salesList\"]' WHERE id=?",f.business).run();
  assert.equal((await adminWrite("/sales/"+bill.id,"GET",undefined,403,f.token)).code,"CONTROL_PAGE_DISABLED");
  await adminWrite("/sales/"+bill.id,"GET",undefined,403,support);
});


test("Invoice shares publish a safe immutable snapshot through an expiring anonymous link", async()=>{
 const f=await saleTypeFixture("invoice-share"),profile=await f.profile("Invoice Register"),native=await start(profile,f.discovery);
 const bill=await write(native,"/sales",{lines:[{...f.line,note:"internal item note"}],note:"private bill note"});
 const path="/sales/"+bill.id+"/invoice-shares";
 const share=await adminWrite(path,"POST",{format:"a4",locale:"en"},201,f.token);
 assert.match(share.token,/^[a-f0-9]{64}$/);assert.ok(share.expires_at-share.created_at===30*86400);
 const response=await request("/api/public/invoices/"+share.token,null);const snapshot=await status(response,200);
 assert.equal(response.headers.get("cache-control"),"no-store");assert.equal(response.headers.get("referrer-policy"),"no-referrer");assert.equal(response.headers.get("access-control-allow-origin"),"*");assert.ok(response.headers.get("x-robots-tag").includes("noindex"));
 assert.equal(snapshot.format,"a4");assert.equal(snapshot.locale,"en");assert.equal(snapshot.detail.sale.id,bill.id);assert.equal(snapshot.detail.lines[0].product_name,"Coffee");
 assert.equal(snapshot.detail.sale.note,null);assert.equal(snapshot.detail.lines[0].note,null);assert.equal(snapshot.detail.sale.created_by_name,null);
 for(const key of ["receipt_json","business_id","customer_id","created_by","profile_id"])assert.equal(snapshot.detail.sale[key],undefined,key);
 assert.deepEqual(snapshot.detail.previous_payments,[]);assert.deepEqual(snapshot.detail.reopens,[]);assert.deepEqual(snapshot.detail.related_sales,[]);
 const saved=await prepare("SELECT token_hash,snapshot_json FROM sale_invoice_shares WHERE id=?",share.id).first();assert.equal(saved.token_hash,createHash("sha256").update(share.token).digest("hex"));assert.ok(!JSON.stringify(saved).includes(share.token));
 await prepare("UPDATE sales SET total_minor=total_minor+100,note='changed private note' WHERE id=?",bill.id).run();
 assert.equal((await status(await request("/api/public/invoices/"+share.token,null),200)).detail.sale.total_minor,snapshot.detail.sale.total_minor);
 const listed=await adminWrite(path,"GET",undefined,200,f.token);assert.equal(listed.shares[0].id,share.id);assert.equal(listed.shares[0].token,undefined);assert.equal(listed.shares[0].token_hash,undefined);assert.equal(listed.shares[0].snapshot_json,undefined);
 await adminWrite(path+"/"+share.id,"DELETE",undefined,200,f.token);await status(await request("/api/public/invoices/"+share.token,null),404);assert.equal((await adminWrite(path,"GET",undefined,200,f.token)).shares.length,0);
});

test("Invoice share management enforces tenant, manager and enabled Sales access", async()=>{
 const f=await saleTypeFixture("invoice-share-access"),other=await saleTypeFixture("invoice-share-foreign");
 const profile=await f.profile("Share register"),native=await start(profile,f.discovery),bill=await write(native,"/sales",{lines:[f.line]});const path="/sales/"+bill.id+"/invoice-shares";
 await status(await request(setup+path,null,"POST",{format:"a4"}),401);await adminWrite(path,"GET",undefined,404,other.token);await adminWrite(path,"POST",{format:"a4"},404,other.token);
 await adminWrite(path,"POST",{format:"unknown"},400,f.token);await adminWrite(path,"POST",{format:"a4",locale:"unknown"},400,f.token);
 const share=await adminWrite(path,"POST",{format:"tax",locale:"km"},201,await supportSessionFor(f.business));
 await adminWrite(path+"/"+share.id,"DELETE",undefined,404,other.token);
 await assert.rejects(prepare("INSERT INTO sale_invoice_shares(id,business_id,sale_id,token_hash,format,locale,snapshot_json,created_by,expires_at) VALUES (?,?,?,?,'a4','en','{}','test',unixepoch()+100)",randomUUID(),other.business,bill.id,randomUUID()).run(),/FOREIGN KEY/);
 await prepare("UPDATE businesses SET disabled_control_pages_json='[\"salesList\"]' WHERE id=?",f.business).run();await adminWrite(path,"GET",undefined,403,f.token);await adminWrite(path,"POST",{format:"a4"},403,f.token);await adminWrite(path+"/"+share.id,"DELETE",undefined,403,f.token);
 await status(await request("/api/public/invoices/"+share.token,null,"POST",{}),405);
});

test("Public invoice links reject invalid tokens, expiry, revoked access and inactive businesses",async()=>{
 const f=await saleTypeFixture("invoice-share-expiry"),profile=await f.profile("Expiry register"),native=await start(profile,f.discovery),bill=await write(native,"/sales",{lines:[f.line]});const path="/sales/"+bill.id+"/invoice-shares";
 const share=await adminWrite(path,"POST",{format:"a5"},201,f.token);
 await status(await request("/api/public/invoices/"+bill.id,null),404);await status(await request("/api/public/invoices/"+"f".repeat(64),null),404);
 await prepare("UPDATE businesses SET is_active=0 WHERE id=?",f.business).run();await status(await request("/api/public/invoices/"+share.token,null),404);await prepare("UPDATE businesses SET is_active=1 WHERE id=?",f.business).run();
 await prepare("UPDATE sale_invoice_shares SET created_at=unixepoch()-100,expires_at=unixepoch()-1 WHERE id=?",share.id).run();await status(await request("/api/public/invoices/"+share.token,null),404);
 assert.equal((await adminWrite(path,"GET",undefined,200,f.token)).shares.length,0);
 const next=await adminWrite(path,"POST",{format:"a4"},201,f.token);await prepare("DELETE FROM sales WHERE id=?",bill.id).run();await status(await request("/api/public/invoices/"+next.token,null),404);assert.equal(await prepare("SELECT COUNT(*) AS n FROM sale_invoice_shares WHERE sale_id=?",bill.id).first("n"),0);
});

test("table layout appearance persists presets and colors and rejects invalid styles", async () => {
  const token = await start(await newProfile("Layout appearance", { table_group_ids: ["patio"] }));
  const endpoint = "/table-groups/patio/layout";
  let revision = (await read(token, endpoint)).table_layout_revision;
  const base = { version: 1, canvas: { width: 1200, height: 800 }, tables: [
    { table_id: "table-a", x: 40, y: 60, width: 80, height: 80, shape: "circle" },
  ] };
  for (const background of [
    "plain", "wood", "tile", "brick", "concrete", "terrazzo", "garden",
    "krama", "lotus", "hol",
    "terracotta", "cobalt", "emerald", "plum", "amber", "ruby",
  ]) {
    const config = { ...base, canvas: { ...base.canvas, background },
      tables: [{ ...base.tables[0], background_color: "#D9B99B" }] };
    const result = await write(token, endpoint, { revision, table_layout_config: config }, 200, randomUUID(), "PUT");
    assert.deepEqual(result.table_layout_config, config);
    assert.deepEqual((await read(token, endpoint)).table_layout_config, config);
    revision = result.table_layout_revision;
  }
  for (const background of ["unknown", "https://example.test/image.png", {}, null]) {
    await write(token, endpoint, { revision, table_layout_config: { ...base, canvas: { ...base.canvas, background } } }, 400, randomUUID(), "PUT");
  }
  for (const background_color of ["red", "#FFF", "#GGFFFF", {}, null]) {
    await write(token, endpoint, { revision, table_layout_config: { ...base,
      tables: [{ ...base.tables[0], background_color }] } }, 400, randomUUID(), "PUT");
  }
  const restored = await write(token, endpoint, { revision, table_layout_config: base }, 200, randomUUID(), "PUT");
  assert.deepEqual(restored.table_layout_config, base);
});

test("table layout uploaded images are scoped, bounded, shared and saved by reference", async () => {
  const token = await start(await newProfile("Uploaded floor plans", { table_group_ids: ["patio"] }));
  const endpoint = "/table-groups/patio/layout";
  const uploadPath = endpoint + "/images";
  const image = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aQS0AAAAASUVORK5CYII=";
  const before = await read(token, endpoint);
  const uploaded = await status(await request(prefix + uploadPath, token, "POST", { image }), 201);
  assert.match(uploaded.id, /^[0-9a-f]{64}$/);
  const stored = await (await runtime.getR2Bucket("MEDIA")).get("private/table-plans/cafe/patio/" + uploaded.id + ".bin");
  assert.equal(stored.customMetadata.encryption, "aes-gcm-v1");
  assert.notDeepEqual(Buffer.from(await stored.arrayBuffer()), Buffer.from(image, "base64"));
  assert.equal(uploaded.width, 1);
  assert.deepEqual(await status(await request(prefix + uploadPath, token, "POST", { image }), 201), uploaded);
  assert.equal((await read(token, endpoint)).table_layout_revision, before.table_layout_revision);
  assert.equal((await read(token, uploadPath + "/" + uploaded.id)).image, image);
  await status(await request(prefix + uploadPath + "/" + uploaded.id, null), 401);
  const publicResponse = await runtime.dispatchFetch("http://localhost/media/" + uploaded.id);
  assert.equal(publicResponse.status, 404);
  const disabled = await start(await newProfile("No image layouts", { table_mode: "disabled" }));
  await status(await request(prefix + uploadPath, disabled, "POST", { image }), 404);
  await prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES ('image-excluded','cafe',?,'Other floor')", main).run();
  const excluded = await start(await newProfile("Excluded image group", { table_group_ids: ["image-excluded"] }));
  await read(excluded, "/table-groups/image-excluded/layout/images/" + uploaded.id, 404);
  const otherLayout = await read(excluded, "/table-groups/image-excluded/layout");
  await write(excluded, "/table-groups/image-excluded/layout", { revision: otherLayout.table_layout_revision,
    table_layout_config: { version: 1, canvas: { width: 1200, height: 800, image: uploaded }, tables: [] } }, 400, randomUUID(), "PUT");
  await read(excluded, uploadPath + "/" + uploaded.id, 404);
  const foreign = await start(await newProfile("Foreign image group", {}, "other-branch"));
  await read(foreign, uploadPath + "/" + uploaded.id, 404);
  const shared = await start(await newProfile("Shared image reader", { table_group_ids: ["patio"] }));
  assert.equal((await read(shared, uploadPath + "/" + uploaded.id)).image, image);
  const config = { version: 1, canvas: { width: 1200, height: 800, image: uploaded }, tables: [] };
  for (const bad of [{ ...uploaded, id: "f".repeat(64) }, { ...uploaded, width: 2 }, { ...uploaded, width: 2401 }]) {
    await write(token, endpoint, { revision: before.table_layout_revision, table_layout_config: { ...config, canvas: { ...config.canvas, image: bad } } }, 400, randomUUID(), "PUT");
  }
  for (const bad of ["invalid base64", Buffer.from("not a PNG").toString("base64"), Buffer.alloc(2 * 1024 * 1024 + 1).toString("base64")]) {
    await status(await request(prefix + uploadPath, token, "POST", { image: bad }), 400);
  }
  const tooWide = Buffer.from(image, "base64"); tooWide.writeUInt32BE(2401, 16);
  await status(await request(prefix + uploadPath, token, "POST", { image: tooWide.toString("base64") }), 400);
  await status(await request(prefix + uploadPath, token, "POST", { image: "a".repeat(2800001) }), 413);
  const saved = await write(token, endpoint, { revision: before.table_layout_revision, table_layout_config: config }, 200, randomUUID(), "PUT");
  assert.deepEqual((await read(shared, endpoint)).table_layout_config.canvas.image, uploaded);
  await write(token, endpoint, { revision: saved.table_layout_revision, table_layout_config: { ...config, canvas: { width: 1200, height: 800 } } }, 200, randomUUID(), "PUT");
  assert.equal((await read(token, endpoint)).table_layout_config.canvas.image, undefined);
});


async function roundingFixture(name, shifts=false) {
  const f=await saleTypeFixture(name);
  await prepare("UPDATE businesses SET currency='KHR',secondary_exchange_rate=0.00025 WHERE id=?",f.business).run();
  await prepare('UPDATE products SET price_cents=417950 WHERE id=?',f.product).run();
  const khr=await adminWrite('/payment-types','POST',{name:'Cash KHR',kind:'cash',currency:'KHR'},201,f.token);
  const card=await adminWrite('/payment-types','POST',{name:'Card USD',kind:'card',currency:'USD'},201,f.token);
  const profile=await f.profile('Rounding',{cashier_shift_enabled:shifts,
    payment_types:[...f.settings.payment_types,{id:khr.id,currency:'KHR'},{id:card.id,currency:'USD'}]});
  const token=await start(profile,f.discovery);
  const settings=()=>read(token,'/settings/currency-rounding');
  const enable=async(enabled)=>write(token,'/settings/currency-rounding',{enabled,version:(await settings()).version},200,randomUUID(),'PUT');
  const sale=()=>write(token,'/sales',{lines:[f.line]});
  const body=(bill,adjustment=10,payments=[f.tender(10449)])=>({revision:bill.revision,expected_total_minor:bill.total_minor,
    payments,currency_rounding_minor:adjustment,currency_rounding_rule:'cash_secondary_v1'});
  return {...f,admin:f.token,profile,token,khr,card,settings,enable,sale,body};
}

test('currency rounding owner policy, strict settlement, receipts, reports and reversals',async()=>{
  const f=await roundingFixture('rounding-live',true);
  assert.equal((await f.settings()).enabled,false);
  assert.equal((await read(f.token,'/context')).capabilities.currency_rounding,true);
  for(const role of ['editor','manager']) {
    const user=f.business+'-'+role;await account(user,f.business,role);
    await prepare('INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES (?,?,?)',f.business,f.profile.id,user).run();
    const token=await start(f.profile,await login(user,f.business));
    await read(token,'/settings/currency-rounding',403);
    await write(token,'/settings/currency-rounding',{enabled:true,version:1},403,randomUUID(),'PUT');
  }
  const shift=await write(f.token,'/cashier-shifts',{});
  const sale=await f.sale();assert.equal(sale.total_minor,417950);
  const close='/sales/'+sale.id+'/checkout',body=f.body(sale);
  assert.equal((await write(f.token,close,body,409)).code,'INVALID_CURRENCY_ROUNDING');
  const old=await f.settings();await f.enable(true);
  await write(f.token,'/settings/currency-rounding',{enabled:false,version:old.version},409,randomUUID(),'PUT');
  const invalid=[
    {...body,currency_rounding_minor:11},
    {...body,payments:[f.tender(10448)]},
    {...body,payments:[{...f.tender(10449),payment_type_id:f.card.id}]},
    {...body,payments:[f.tender(10448),{payment_type_id:f.khr.id,currency:'KHR',amount_minor:40}]},
    {...body,payments:[f.tender(10450),{...f.tender(1),entry_type:'change'}]},
  ];
  for(const payload of invalid) assert.equal((await write(f.token,close,payload,409)).code,'INVALID_CURRENCY_ROUNDING');
  await write(f.token,close,{...body,currency_rounding_rule:'forged'},400);
  const key=randomUUID();const paid=await write(f.token,close,body,200,key);
  assert.deepEqual(await write(f.token,close,body,200,key),paid);
  assert.equal(paid.total_minor,417950);assert.equal(paid.tip_minor,0);
  assert.equal(paid.currency_rounding_minor,10);assert.equal(paid.currency_rounding_rule,'cash_secondary_v1');
  assert.equal(paid.payments[0].amount_minor,10449);
  const detail=await read(f.token,'/sales/'+sale.id);assert.equal(detail.currency_rounding_minor,10);
  assert.equal((await read(f.token,'/sales')).sales.find(row=>row.id===sale.id).currency_rounding_minor,10);
  const report=await read(f.token,'/cashier-shifts/'+shift.id+'/summary');
  assert.equal(report.sales[0].currency_rounding_minor,10);assert.equal(report.sales[0].amount_minor,417950);
  const printable = await adminWrite('/cashier-shifts/'+shift.id+'/summary-report','GET',undefined,200,f.admin);
  assert.equal(printable.record.working_day_id,null);
  assert.equal(printable.sales[0].currency_rounding_minor,10);
  assert.equal(printable.transactions.find(row=>row.id===sale.id).currency_rounding_minor,10);
  const dashboard=await adminWrite('/dashboard?from='+paid.business_date+'&to='+paid.business_date,'GET',undefined,200,f.admin);
  assert.equal(dashboard.summary.net_minor,417950);assert.equal(dashboard.summary.currency_rounding_minor,10);
  assert.equal(dashboard.summary.collected_minor,417960);assert.equal(dashboard.summary.conversion_rounding_minor,0);
  const dashboardDetail=await adminWrite('/dashboard/sales/'+sale.id,'GET',undefined,200,f.admin);
  assert.equal(dashboardDetail.sale.reporting_payable_minor,417960);
  const share=await adminWrite('/sales/'+sale.id+'/invoice-shares','POST',{format:'a4'},201,f.admin);
  const invoice=await status(await request('/api/public/invoices/'+share.token,null),200);
  assert.equal(invoice.detail.sale.currency_rounding_minor,10);
  const counts=await reconciliation(f.token,shift);
  assert.equal(counts.counts.find(row=>row.currency==='USD'&&row.payment_type_id===f.tender(0).payment_type_id).expected_minor,10449);
  await f.enable(false); // Refunds must preserve the original rule, even after disabling it.
  await write(f.token,'/sales/'+sale.id+'/reverse',{reason:'Return',expected_currency_rounding_minor:9},409);
  const reversed=await write(f.token,'/sales/'+sale.id+'/reverse',{reason:'Return',expected_currency_rounding_minor:10});
  assert.equal(reversed.currency_rounding_minor,-10);assert.equal(reversed.total_minor,-417950);
  assert.equal(reversed.payments[0].amount_minor,-10449);
  assert.equal((await read(f.token,'/cashier-shifts/'+shift.id+'/summary')).sales[0].currency_rounding_minor,0);
});

test('currency rounding losses and reopened bills keep an auditable paid snapshot',async()=>{
  const f=await roundingFixture('rounding-reopen');await f.enable(true);
  await prepare('UPDATE products SET price_cents=417970 WHERE id=?',f.product).run();
  const sale=await f.sale();
  const paid=await write(f.token,'/sales/'+sale.id+'/checkout',f.body(sale,-10),200);
  assert.equal(paid.currency_rounding_minor,-10);
  const reopened=await write(f.token,'/sales/'+sale.id+'/reopen',{reason:'Correct order',revision:paid.revision},200);
  assert.equal(reopened.currency_rounding_minor,0);assert.equal(reopened.currency_rounding_rule,null);
  const snapshot=JSON.parse(await prepare('SELECT paid_snapshot_json FROM pos_sale_reopens WHERE sale_id=?',sale.id).first('paid_snapshot_json'));
  assert.equal(snapshot.currency_rounding_minor,-10);
  await f.enable(false);
  const exact=await write(f.token,'/sales/'+sale.id+'/checkout',{
    revision:reopened.revision,expected_total_minor:417970,
    payments:[{payment_type_id:f.khr.id,currency:'KHR',amount_minor:417970}],
  },200);
  assert.equal(exact.currency_rounding_minor,0);assert.equal(exact.payments.length,1);
});

test('currency rounding store imports verify cash, saved rate and sequence before committing',async()=>{
  const f=await roundingFixture('rounding-store');await f.enable(true);
  const publicKey=generateKeyPairSync('ed25519').publicKey.export({format:'jwk'}).x;
  await write(f.token,'/devices',{device_id:randomUUID(),device_name:'Rounding store',public_key:Buffer.from(publicKey,'base64url').toString('hex')});
  const {epoch}=await write(f.token,'/store-authority',{}),context=await read(f.token,'/context');
  const id=randomUUID(),key=randomUUID();
  const payload={currency:'KHR',exchange_rate:'0.00025',tax_mode:'disabled',tax_rate_bps:0,table_mode:'disabled',
    customer_id:'walkin_'+f.business,customer_name:'Walk-in',
    expected_context:{business_date:context.local_date,working_day_id:null,shift_id:null},
    lines:[{line_key:'rounding-line',product_id:f.product,product_name:'Coffee',price_list_id:'',quantity:1,
      unit_price_minor:417950,subtotal_minor:417950,discount_minor:0,tax_minor:0,total_minor:417950}],
    total_minor:417950,payment_types:context.payment_types,payments:[f.tender(10449)],
    currency_rounding_minor:10,currency_rounding_rule:'cash_secondary_v1',receipt:{business_name:f.business,template:{show_tax:false},copies:1}};
  const event={epoch,sequence:1,kind:'checkout',resource_id:id,occurred_at:new Date().toISOString(),
    settings:{working_day_enabled:false,cashier_shift_enabled:false},payload};
  await write(f.token,'/store-operations',{...event,payload:{...payload,currency_rounding_minor:11}},409);
  assert.equal((await read(f.token,'/store-authority')).authority.last_sequence,0);
  const forgedCash={...event,payload:{...payload,
    payment_types:context.payment_types.filter(type=>type.id===f.card.id).map(type=>({...type,kind:'cash'})),
    payments:[{...f.tender(10449),payment_type_id:f.card.id}]}};
  assert.equal((await write(f.token,'/store-operations',forgedCash,409)).code,'INVALID_CURRENCY_ROUNDING');
  assert.equal((await read(f.token,'/store-authority')).authority.last_sequence,0);
  const paid=await write(f.token,'/store-operations',event,201,key);
  assert.equal(paid.currency_rounding_minor,10);assert.equal(paid.secondary_exchange_rate,'0.00025');
  assert.deepEqual(await write(f.token,'/store-operations',event,201,key),paid);
  assert.equal((await read(f.token,'/store-authority')).authority.last_sequence,1);
});


test("Sales loads and counts saved bills when its count cache table is unavailable", async () => {
  const f = await saleTypeFixture("sales-without-count-cache");
  const token = await start(await f.profile("Sales register"), f.discovery);
  const bill = await write(token, "/sales", { lines: [f.line] });
  await prepare("ALTER TABLE selling_list_counts RENAME TO selling_list_counts_test_backup").run();
  try {
    const sales = await adminWrite("/sales?branch_id=" + f.branch + "&page_size=1", "GET", undefined, 200, f.token);
    assert.equal(sales.total, 1);
    assert.equal(sales.has_more, false);
    assert.deepEqual(sales.sales.map(row => row.id), [bill.id]);
  } finally {
    await prepare("ALTER TABLE selling_list_counts_test_backup RENAME TO selling_list_counts").run();
  }
});

test("Selling list caches isolate branches and refresh balances, floor occupancy and historical choices", async t => {
  const f = await saleTypeFixture('selling-list-cache');
  const group = 'selling-list-main', table = 'selling-list-01', otherBranch = 'selling-list-annex';
  await db.batch([
    prepare("INSERT INTO branches(id,business_id,slug,name) VALUES (?,?,'annex','Annex')", otherBranch, f.business),
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Room')", group, f.business, f.branch),
    prepare("INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token) VALUES (?,?,?,?,'01','Table 01',?)",
      table, f.business, f.branch, group, randomUUID()),
  ]);
  const profile = await f.profile('Room register', { table_mode: 'optional' }), native = await start(profile, f.discovery);
  const bill = await write(native, '/sales', { table_id: table, lines: [{ ...f.line, quantity: 5 }] });
  const measure = async path => {
    const res = await request(setup + path, f.token, 'GET', undefined, undefined, { 'x-test-d1-reads': '1' });
    assert.equal(res.headers.get('cache-control'), 'private, no-store');
    return { body: await status(res, 200), cache: res.headers.get('x-report-cache'),
      reads: Number(res.headers.get('x-test-rows-read')), saleQueries: Number(res.headers.get('x-test-sale-queries')) };
  };
  const list = '/sales?branch_id=' + f.branch, pending = list + '&scope=pending', floor = '/table-plan?branch_id=' + f.branch;
  for (const path of [list, pending, floor]) {
    const cold = await measure(path), warm = await measure(path);
    assert.equal(cold.cache, 'MISS'); assert.equal(warm.cache, 'HIT');
    assert.equal(warm.saleQueries, 0); assert.ok(warm.reads < cold.reads);
    t.diagnostic(path + ': ' + cold.reads + ' -> ' + warm.reads + ' rows, 0 repeat sale queries');
  }
  await measure('/sales');
  await prepare(`INSERT INTO sales(id,business_id,branch_id,profile_id,status,business_date,currency,secondary_exchange_rate,
    tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by)
    SELECT 'selling-list-annex-bill',business_id,?,NULL,'open',business_date,currency,secondary_exchange_rate,
      tax_mode,tax_rate_bps,subtotal_minor,tax_minor,total_minor,customer_id,customer_name,receipt_json,created_at,updated_at,created_by,updated_by
    FROM sales WHERE id=?`, otherBranch, bill.id).run();
  for (const path of [list, pending, floor]) assert.equal((await measure(path)).cache, 'HIT', path);
  assert.equal((await measure('/sales')).body.total, 2);
  assert.equal((await measure('/sales?branch_id=' + otherBranch)).body.sales[0].id, 'selling-list-annex-bill');
  await prepare("UPDATE sales SET branch_id=?,status='paid' WHERE id='selling-list-annex-bill'", f.branch).run();
  assert.equal((await measure(list)).body.total, 2);
  assert.equal((await measure(pending)).body.total, 1);
  assert.equal((await measure('/sales?branch_id=' + otherBranch)).body.total, 0);
  await prepare("DELETE FROM sales WHERE id='selling-list-annex-bill'").run();
  assert.equal((await measure(list)).body.total, 1);
  assert.equal((await measure('/sales')).body.total, 1);
  const choices = '/sales/filter-options';
  await measure(choices);
  const paymentId = randomUUID(), amount = 1;
  await prepare(`INSERT INTO sale_payments(id,sale_id,line_number,payment_type_id,payment_type_name,payment_kind,currency,entry_type,amount_minor)
    VALUES (?,?,1,?,'Cash','cash','USD','tender',?)`, paymentId, bill.id, f.tender(amount).payment_type_id, amount).run();
  assert.equal((await measure(choices)).cache, 'HIT', 'payments using an existing method retain the directory');
  for (const path of [list, pending]) {
    const updated = await measure(path);
    assert.equal(updated.cache, 'MISS');
    assert.equal(updated.body.sales[0].paid_minor, amount);
    assert.equal(updated.body.sales[0].payment_status, 'partially_paid');
  }
  const partial = await measure(floor);
  assert.equal(partial.cache, 'MISS');
  assert.equal(partial.saleQueries, 1, 'a partial payment reuses the paid table totals');
  assert.equal(partial.body.summary.occupied, 1);
  assert.equal(partial.body.summary.outstanding[0].amount_minor, bill.total_minor - amount);
  await prepare("UPDATE sale_products SET quantity=3 WHERE sale_id=?", bill.id).run();
  assert.equal((await measure(floor)).body.tables[0].sales[0].item_quantity, 3);
  const secondTable = 'selling-list-02';
  await prepare("INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token) VALUES (?,?,?,?,'02','Table 02',?)",
    secondTable, f.business, f.branch, group, randomUUID()).run();
  await prepare("UPDATE sales SET table_id=? WHERE id=?", secondTable, bill.id).run();
  const moved = await measure(floor);
  assert.deepEqual(moved.body.tables.map(row => [row.id,row.status]), [[table,'available'],[secondTable,'occupied']]);
  await prepare("UPDATE sales SET table_id=? WHERE id=?", table, bill.id).run();
  await prepare("DELETE FROM sale_payments WHERE id=?", paymentId).run();
  assert.equal((await measure(pending)).body.sales[0].paid_minor, 0);
  const settled = await write(native, '/sales/' + bill.id + '/checkout',
    { revision: bill.revision, expected_total_minor: bill.total_minor, payments: [f.tender(bill.total_minor)] }, 200);
  assert.equal((await measure(pending)).body.total, 0);
  assert.equal((await measure(list)).body.sales[0].status, 'paid');
  const released = await measure(floor);
  assert.equal(released.body.tables[0].status, 'available');
  assert.equal(released.body.summary.served_count, 1);
  assert.equal(released.body.summary.net_sales[0].amount_minor, settled.total_minor);
  await prepare("UPDATE sales SET customer_id='missing-customer',customer_name='Archived guest' WHERE id=?", bill.id).run();
  assert.equal((await measure(pending)).cache, 'HIT', 'editing a closed sale leaves pending pages reusable');
  assert.ok((await measure(choices)).body.customers.some(row => row.id === 'missing-customer' && row.name === 'Archived guest'));
  await prepare("UPDATE branches SET name='Updated branch' WHERE id=?", f.branch).run();
  assert.equal((await measure(list)).body.sales[0].branch_name, 'Updated branch');
  assert.equal((await measure(floor)).body.groups[0].branch_name, 'Updated branch');
  // Once the reservation expires, the next cached read must release the table without a booking edit.
  const starts = new Date(), ends = new Date(starts.getTime() + 3500);
  await prepare(`INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,
    timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_language,terms_version,terms_text,table_id,release_at)
    VALUES (?,?,?,?,'fixture',?,'12:00',?,'UTC',2,'Guest','000','none','','','confirmed','en','v1','Fixture',?,?)`,
    randomUUID(), f.business, f.branch, randomUUID(), released.body.date, starts.toISOString(), table, ends.toISOString()).run();
  const held = await measure(floor);
  assert.equal(held.body.tables[0].status, 'booked');
  assert.equal(held.saleQueries, 0);
  await new Promise(resolve => setTimeout(resolve, Math.max(0, ends.getTime() - Date.now() + 25)));
  const expired = await measure(floor);
  assert.equal(expired.cache, 'HIT'); assert.equal(expired.saleQueries, 0);
  assert.equal(expired.body.tables[0].status, 'available');

  // Complete a real checkout after the open-bills query has read the old row.
  // A cache fill must return the coherent ledger even across that exact interleaving.
  const racingBill = await write(native, '/sales', { table_id: table, lines: [f.line] });
  const module = await build({ entryPoints: [resolve(root, 'apps/control/worker/posAdminTablePlan.ts')],
    platform: 'node', bundle: true, format: 'esm', write: false });
  const { readAdminTablePlan } = await import('data:text/javascript;base64,' + Buffer.from(module.outputFiles[0].contents).toString('base64'));
  let checkoutRan = false;
  const originals = new Map();
  const interleaved = {
    prepare(query) {
      const statement = db.prepare(query);
      if (!query.includes('INDEXED BY idx_pos_open_bill_branch')) return statement;
      return { bind(...params) {
        const bound = statement.bind(...params);
        const intercepted = { async all() {
          const oldBills = await bound.all();
          if (!checkoutRan) {
            checkoutRan = true;
            await write(native, '/sales/' + racingBill.id + '/checkout', { revision: racingBill.revision,
              expected_total_minor: racingBill.total_minor, payments: [f.tender(racingBill.total_minor)] }, 200);
          }
          return oldBills;
        } };
        originals.set(intercepted, bound);
        return intercepted;
      } };
    },
    batch: statements => db.batch(statements.map(statement => originals.get(statement) ?? statement)),
  };
  const concurrent = await (await readAdminTablePlan(interleaved, new URL(setup + floor, 'https://local.test'), f.business)).json();
  assert.ok(checkoutRan); assert.equal(concurrent.summary.open_bills, 0); assert.equal(concurrent.summary.served_count, 2);
  assert.equal(concurrent.tables[0].status, 'available');
});

test("Pending Sales filters unclosed bills before counting and pagination and inherits Sales access",async()=>{
  const f=await saleTypeFixture("admin-pending-sales"),other=await saleTypeFixture("admin-pending-foreign");
  const profile=await f.profile("Pending register"),native=await start(profile,f.discovery);
  const states=["open","submitted","bill_requested","paid","cancelled","open","submitted","bill_requested"];
  const saved=[];
  for(let index=0;index<states.length;index++){
    const bill=await write(native,"/sales",{lines:[f.line]});
    await prepare("UPDATE sales SET status=?,document_number=?,total_minor=? WHERE business_id=? AND id=?",states[index],"PEND-"+index,100+index,f.business,bill.id).run();
    saved.push({...bill,status:states[index]});
  }
  const get=(params="",expected=200,token=f.token)=>adminWrite("/sales?scope=pending&"+params,"GET",undefined,expected,token);
  const first=await get("sort_by=total_minor&sort_direction=asc&page_size=2"),second=await get("sort_by=total_minor&sort_direction=asc&page_size=2&page=2"),last=await get("sort_by=total_minor&sort_direction=asc&page_size=2&page=3");
  assert.equal(first.total,6);assert.equal(first.has_more,true);assert.equal(last.has_more,false);
  assert.deepEqual([...first.sales,...second.sales,...last.sales].map(s=>s.id),[0,1,2,5,6,7].map(index=>saved[index].id));
  assert.equal((await get("status=submitted")).total,2);
  assert.equal((await get("status=paid")).total,0);assert.equal((await get("status=cancelled")).total,0);
  assert.equal((await get("query=PEND-7")).sales[0].id,saved[7].id);
  assert.equal((await get("profile_id="+profile.id+"&business_date_from="+saved[0].business_date)).total,6);
  assert.equal((await get("",200,other.token)).total,0);
  const all=await adminWrite("/sales","GET",undefined,200,f.token);assert.equal(all.total,8);
  await adminWrite("/sales?scope=unknown","GET",undefined,400,f.token);
  const access=async()=> (await status(await request("/api/admin/workspace-access",f.token),200)).accessibleControlPages;
  assert.ok((await access()).includes("pendingSales"));
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"pendingSales\"]' WHERE id=?",f.business).run();
  assert.equal((await access()).includes("pendingSales"),false);assert.ok((await access()).includes("salesList"));
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"salesList\"]' WHERE id=?",f.business).run();
  assert.equal((await access()).includes("pendingSales"),false);await get("",403);
});

test("Admin table plan separates live occupancy from today's table totals and scopes tables, bills and layouts",async()=>{
  const f=await saleTypeFixture('admin-table-plan'),other=await saleTypeFixture('admin-table-plan-foreign');
  const group=f.business+'_group',otherGroup=f.business+'_other_group',inactiveGroup=f.business+'_inactive_group';
  await db.batch([
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Main floor')",group,f.business,f.branch),
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Terrace')",otherGroup,f.business,f.branch),
    prepare("INSERT INTO table_groups(id,business_id,branch_id,name,is_active) VALUES (?,?,?,'Inactive',0)",inactiveGroup,f.business,f.branch),
  ]);
  const tableIds=Array.from({length:7},(_,i)=>f.business+'_table_'+i);
  await db.batch(tableIds.map((id,i)=>prepare("INSERT INTO restaurant_tables(id,business_id,branch_id,group_id,code,label,public_token,is_active) VALUES (?,?,?,?,?,?,?,?)",id,f.business,f.branch,i===5?otherGroup:i===6?inactiveGroup:group,'T0'+i,'Table '+i,randomUUID(),i===4?0:1)));
  const profile=await f.profile('Table plan register',{table_mode:'optional'}),native=await start(profile,f.discovery);
  const get=(query='',expected=200,token=f.token)=>adminWrite('/table-plan'+(query?'?'+query:''),'GET',undefined,expected,token);
  const initial=await get(),today=initial.date;
  const ids=[];
  async function bill(table,index,status,amount,currency='USD',date=today,extra={}){
    const created=await write(native,'/sales',{lines:[f.line]});ids[index]=created.id;
    await prepare("UPDATE sales SET additional_table_bill=1,table_id=?,table_code=?,table_label=?,status=?,total_minor=?,currency=?,business_date=?,created_at=?,reverses_sale_id=? WHERE business_id=? AND id=?",table,table?'T':null,table?'Table':null,status,amount,currency,date,date+'T01:00:00Z',extra.reverses||null,f.business,created.id).run();return created.id;
  }
  await bill(tableIds[0],0,'open',200,'USD','2026-01-01');
  await bill(tableIds[0],1,'bill_requested',300);
  await bill(tableIds[1],2,'submitted',10000,'KHR');
  const paid=await bill(tableIds[2],3,'paid',1000);
  await bill(tableIds[2],4,'paid',-250,'USD',today,{reverses:paid});
  await bill(tableIds[2],5,'paid',4000,'KHR');
  await bill(tableIds[2],6,'paid',9000,'USD','2026-01-01');
  await bill(tableIds[3],7,'cancelled',700);
  await bill(null,8,'paid',50000);
  await bill(tableIds[4],9,'paid',80000);
  for(const tableId of [tableIds[0],tableIds[3]])await prepare("INSERT INTO bookings(id,business_id,branch_id,submission_id,request_hash,arrival_date,arrival_time,arrival_at,timezone,pax,guest_name,guest_phone,preference,preference_text,note,status,terms_language,terms_version,terms_text,table_id) VALUES (?,?,?,?,?,?,'12:00',?,'Asia/Phnom_Penh',2,'Fixture guest','000','none','','','confirmed','en','v1','Fixture terms',?)",randomUUID(),f.business,f.branch,randomUUID(),'fixture',today,new Date().toISOString(),tableId).run();
  const report=await get();
  assert.equal(report.timezone,'Asia/Phnom_Penh');assert.equal(report.summary.tables,5);
  assert.equal(report.summary.occupied,2);assert.equal(report.summary.open_bills,3);assert.equal(report.summary.available,2);assert.equal(report.summary.booked,1);assert.equal(report.summary.bill_requested,1);
  assert.deepEqual(report.summary.outstanding,[{currency:'KHR',amount_minor:10000},{currency:'USD',amount_minor:500}]);
  assert.deepEqual(report.summary.net_sales,[{currency:'KHR',amount_minor:4000},{currency:'USD',amount_minor:750}]);assert.equal(report.summary.served_count,2);
  const occupied=report.tables.find(table=>table.id===tableIds[0]);assert.equal(occupied.status,'bill_requested');assert.deepEqual(occupied.sales.map(sale=>sale.id),[ids[0],ids[1]]);assert.equal(occupied.sales[0].item_quantity,1);
  assert.equal(report.tables.find(table=>table.id===tableIds[2]).served_count,2);assert.equal(report.tables.some(table=>table.id===tableIds[4]||table.id===tableIds[6]),false);
  assert.equal((await get('group_id='+otherGroup)).summary.tables,1);
  assert.equal((await get('branch_id='+f.branch+'&group_id='+group)).summary.tables,4);
  assert.equal((await get('',200,other.token)).tables.length,0);await get('branch_id='+other.branch,404);
  const foreignGroup=other.business+'_group';await prepare("INSERT INTO table_groups(id,business_id,branch_id,name) VALUES (?,?,?,'Private group')",foreignGroup,other.business,other.branch).run();await get('group_id='+foreignGroup,404);
  const image='iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+aQS0AAAAASUVORK5CYII=';
  const uploaded=await status(await request(prefix+'/table-groups/'+group+'/layout/images',native,'POST',{image}),201);
  const layout={version:1,canvas:{width:800,height:600,image:uploaded},tables:[{table_id:tableIds[0],x:20,y:20,width:100,height:100,shape:'circle'}]};
  await write(native,'/table-groups/'+group+'/layout',{revision:0,table_layout_config:layout},200,randomUUID(),'PUT');
  assert.deepEqual((await get()).groups.find(row=>row.id===group).layout,layout);
  const imagePath=setup+'/table-plan/groups/'+group+'/images/'+uploaded.id;
  const response=await request(imagePath,f.token);assert.equal(response.status,200);assert.equal(response.headers.get('content-type'),'image/png');assert.match(response.headers.get('cache-control'),/no-store/);assert.deepEqual(Buffer.from(await response.arrayBuffer()),Buffer.from(image,'base64'));
  await status(await request(imagePath,null),401);await status(await request(imagePath,other.token),404);
  const access=async()=> (await status(await request('/api/admin/workspace-access',f.token),200)).accessibleControlPages;
  assert.ok((await access()).includes('tablePlan'));
  for(const disabled of [['tablePlan'],['salesList']]){
    await prepare('UPDATE businesses SET disabled_control_pages_json=? WHERE id=?',JSON.stringify(disabled),f.business).run();
    await get('',403);await status(await request(imagePath,f.token),403);assert.equal((await access()).includes('tablePlan'),false);
  }
});


test("native shift and working day reports include merge destinations and cash drawer activity", async () => {
  const f = await saleTypeFixture("native-report-merge-cash");
  const paymentId = f.settings.payment_types[0].id;
  const profile = await f.profile("Merge counter", {
    working_day_enabled: true, cashier_shift_enabled: true,
    payment_types: [{ id: paymentId, currency: "USD", allow_cash_float: true }],
  });
  const native = await start(profile, f.discovery);
  const day = await write(native, "/working-days", {});
  const shift = await write(native, "/cashier-shifts", { opening_cash: [f.tender(1000)] });
  await write(native, "/cashier-shifts/" + shift.id + "/cash-floats", { ...f.tender(200), kind: "cash_in", reason: "Top up" });
  await write(native, "/cashier-shifts/" + shift.id + "/cash-floats", { ...f.tender(100), kind: "cash_out", reason: "Drop" });
  let target = await write(native, "/sales", { lines: [f.line] });
  target = await write(native, "/sales/" + target.id + "/checkout", {
    revision: target.revision, expected_total_minor: target.total_minor, payments: [f.tender(target.total_minor)],
  }, 200);
  const source = await write(native, "/sales", { lines: [f.line] });
  await write(native, "/sales/" + source.id + "/cancel", { revision: source.revision, reason: "Merge bill into " + target.id }, 200);
  for (const [kind, id] of [["cashier-shifts", shift.id], ["working-days", day.id]]) {
    const report = await read(native, "/" + kind + "/" + id + "/summary?include_bills=true");
    const row = report.bill_rows.find(row => row.id === source.id);
    assert.equal(row.reason, "Merge bill into " + target.id);
    assert.equal(row.merged_into_bill_id, target.id);
    assert.equal(row.merged_into_document_number, target.document_number);
    assert.equal(report.cash.find(row => row.kind === "opening").amount_minor, 1000);
    assert.equal(report.cash.find(row => row.kind === "cash_in").amount_minor, 200);
    assert.equal(report.cash.find(row => row.kind === "cash_out").amount_minor, 100);
    assert.equal(report.payments.filter(row => row.payment_kind === "cash").reduce((sum, row) => sum + row.amount_minor, 0), target.total_minor);
  }
});

test('Admin sale form applies amount and percentage item discounts with optional tax, retaining no-tax edits', async () => {
  const f = await saleTypeFixture('admin-discount-tax');
  await prepare('UPDATE products SET price_cents=10 WHERE id=?', f.product).run();
  const vat = { ...compoundTax, id: 'vat-10', tax_name: 'VAT 10%', tax_2_rate: 0, tax_3_rate: 0 };
  const inclusive = { ...vat, id: 'vat-inclusive', tax_name: 'VAT included', tax_mode: 'inclusive' };
  const profile = await f.profile('Invoice tax register', { tax_rules: [vat, inclusive], default_tax_rule_id: vat.id });
  const base = setup + '/sales', scoped = '?profile_id=' + profile.id;
  const options = await status(await request(base + '/form-options', f.token), 200);
  const context = await status(await request(base + '/form-context' + scoped, f.token), 200);
  const customer = options.customers.find(row => row.is_walk_in);
  let body = { customer_id: customer.id, sale_type: 'take_away', posting_date: context.business_date,
    apply_tax: true, tax_rule_id: vat.id,
    lines: [{ ...f.line, line_key: 'discounted-item', quantity: 2, discount_minor: 300, discount_note: 'Offer' }] };
  const quote = async input => status(await request(base + '/quote' + scoped, f.token, 'POST', input), 200);
  const amount = await quote(body);
  assert.equal(amount.lines[0].subtotal_minor, 2000);
  assert.equal(amount.lines[0].discount_minor, 300);
  assert.equal(amount.lines[0].tax_minor, 170);
  assert.equal(amount.lines[0].total_minor, 1870);
  assert.equal(amount.totals.discount_minor, 300);
  assert.equal(amount.totals.tax_minor, 170);
  assert.equal(amount.totals.total_minor, 1870);
  let sale = await status(await request(base + scoped, f.token, 'POST', { ...body, expected_total_minor: 1870 }, randomUUID()), 201);
  const edit = base + '/' + sale.id + '/form';
  body = { ...body, sale_id: sale.id, lines: [{ ...body.lines[0], quantity: 3, discount_minor: 0, discount_bps: 1500 }] };
  const percent = await quote(body);
  assert.equal(percent.lines[0].discount_minor, 450);
  assert.equal(percent.lines[0].tax_minor, 255);
  assert.equal(percent.totals.total_minor, 2805);
  const save = async (input, total) => {
    const { sale_id, ...fields } = input;
    sale = await status(await request(edit, f.token, 'PATCH', { ...fields, revision: sale.revision, expected_total_minor: total }, randomUUID()), 200);
    assert.equal(sale.total_minor, total);
    assert.equal(sale.lines[0].discount_minor, input.lines[0].discount_bps ? 450 : input.lines[0].discount_minor);
  };
  await save(body, 2805);
  body = { ...body, apply_tax: false, tax_rule_id: null };
  const noTax = await quote(body);
  assert.equal(noTax.lines[0].tax_minor, 0);
  assert.equal(noTax.totals.discount_minor, 450);
  assert.equal(noTax.totals.total_minor, 2550);
  await save(body, 2550);
  const reopened = await status(await request(edit, f.token), 200);
  assert.equal(reopened.tax_mode, 'disabled');
  assert.equal(reopened.tax_rate_bps, 0);
  assert.equal(reopened.receipt.apply_tax, false);
  assert.equal(reopened.receipt.tax_rule_id, null);
  const { apply_tax, tax_rule_id, ...legacy } = body;
  assert.equal((await quote(legacy)).totals.tax_minor, 0, 'omitted fields must not restore profile default tax');
  body = { ...body, apply_tax: true, tax_rule_id: inclusive.id, lines: [{ ...body.lines[0], discount_bps: null, discount_minor: 100 }] };
  const included = await quote(body);
  assert.equal(included.lines[0].subtotal_minor, 2727);
  assert.equal(included.lines[0].discount_minor, 100);
  assert.equal(included.totals.tax_minor, 263);
  assert.equal(included.totals.total_minor, 2890);
  await save(body, 2890);
  assert.equal(sale.tax_mode, 'inclusive');
  assert.equal(sale.receipt.apply_tax, true);
  assert.equal(sale.receipt.tax_rule_id, inclusive.id);
  await status(await request(base + '/quote' + scoped, f.token, 'POST', { ...body, apply_tax: 'true' }), 400);
});

test('Admin sale form whole-bill discounts recalculate tax and partial balances and persist edits', async () => {
  const f = await saleTypeFixture('admin-bill-discount');
  await prepare('UPDATE products SET price_cents=10 WHERE id=?', f.product).run();
  const vat = { ...compoundTax, id: 'bill-vat', tax_name: 'VAT 10%', tax_2_rate: 0, tax_3_rate: 0 };
  const inclusive = { ...vat, id: 'bill-included', tax_name: 'Included VAT', tax_mode: 'inclusive' };
  const profile = await f.profile('Bill discounts', { tax_rules: [vat, inclusive], default_tax_rule_id: vat.id });
  const base = setup + '/sales', scoped = '?profile_id=' + profile.id;
  const options = await status(await request(base + '/form-options', f.token), 200);
  const context = await status(await request(base + '/form-context' + scoped, f.token), 200);
  let body = { customer_id: options.customers.find(row => row.is_walk_in).id, sale_type: 'take_away', posting_date: context.business_date,
    tax_rule_id: vat.id, apply_tax: true, note: 'Customer note', bill_discount: { percent_bps: 1000 },
    lines: [{ ...f.line, line_key: 'item-discount', discount_minor: 100 }, { ...f.line, line_key: 'bill-discount' }], payments: [] };
  const getQuote = async input => status(await request(base + '/quote' + scoped, f.token, 'POST', input), 200);
  const first = await getQuote(body);
  assert.equal(first.bill_discount_base_minor, 1000);
  assert.equal(first.totals.discount_minor, 200);
  assert.equal(first.totals.tax_minor, 180);
  assert.equal(first.totals.total_minor, 1980);
  assert.equal(first.lines[0].discount_minor, 100);
  assert.equal(first.lines[1].discount_minor, 0);
  body.payments = [{ ...f.tender(1500), id: randomUUID(), payment_date: context.business_date }];
  let sale = await status(await request(base + scoped, f.token, 'POST', { ...body, expected_total_minor: 1980 }, randomUUID()), 201);
  assert.equal(sale.paid_minor, 1500);
  assert.equal(sale.balance_minor, 480);
  assert.equal(sale.payment_status, 'partially_paid');
  assert.deepEqual(sale.bill_discount, { percent_bps: 1000, note: '' });
  assert.equal(sale.note, 'Customer note');
  const edit = base + '/' + sale.id + '/form';
  body = { ...body, sale_id: sale.id, payments: [], bill_discount: { amount_minor: 200, note: 'Member' } };
  const fixed = await getQuote(body);
  assert.equal(fixed.totals.discount_minor, 300);
  assert.equal(fixed.totals.tax_minor, 170);
  assert.equal(fixed.totals.total_minor, 1870);
  assert.equal(fixed.balance_minor, 370);
  const save = async (input, total) => {
    const { sale_id, ...fields } = input;
    sale = await status(await request(edit, f.token, 'PATCH', { ...fields, revision: sale.revision, expected_total_minor: total }, randomUUID()), 200);
  };
  await save(body, 1870);
  const reopened = await status(await request(edit, f.token), 200);
  assert.deepEqual(reopened.bill_discount, { amount_minor: 200, note: 'Member' });
  assert.equal(reopened.balance_minor, 370);
  const moreItems = await getQuote({ ...body, lines: [body.lines[0], { ...body.lines[1], quantity: 2 }] });
  assert.equal(moreItems.totals.total_minor, 2970);
  assert.equal(moreItems.totals.tax_minor, 270);
  assert.equal(moreItems.balance_minor, 1470);
  await status(await request(base + '/quote' + scoped, f.token, 'POST', { ...body, bill_discount: { percent_bps: 10000 } }), 400);
  // Omitting a bill discount retains it; null explicitly removes it.
  const { bill_discount, ...omitted } = body;
  assert.equal((await getQuote(omitted)).totals.total_minor, 1870);
  body = { ...body, bill_discount: null };
  assert.equal((await getQuote(body)).balance_minor, 590);
  await save(body, 2090);
  assert.equal(sale.bill_discount, null);
  body = { ...body, tax_rule_id: inclusive.id, bill_discount: { amount_minor: 100 } };
  const included = await getQuote(body);
  assert.equal(included.totals.discount_minor, 200);
  assert.equal(included.totals.tax_minor, 162);
  assert.equal(included.totals.total_minor, 1780);
  assert.equal(included.balance_minor, 280);
  body.payments = [{ ...f.tender(280), id: randomUUID(), payment_date: context.business_date }];
  await save(body, 1780);
  assert.equal(sale.payment_status, 'paid');
  assert.equal(sale.balance_minor, 0);
  assert.equal(sale.payments.length, 2);
  for (const invalid of [{ amount_minor: 1, percent_bps: 1000 }, { percent_bps: 10001 }, { amount_minor: -1 }])
    await status(await request(base + '/quote' + scoped, f.token, 'POST', { ...body, payments: [], bill_discount: invalid }), 400);
});

test('Admin bill discounts skip non-discountable and already discounted lines in quotes, saves and edits', async () => {
  const f = await saleTypeFixture('admin-bill-eligibility');
  const excludedId = f.business + '-no-discount';
  await prepare(`INSERT INTO products(id,business_id,category_id,name,slug,price_cents,allow_discount)
    SELECT ?,business_id,category_id,'No discounts','no-discounts',100,0 FROM products WHERE id=?`, excludedId, f.product).run();
  const added = { ...compoundTax, id: 'eligibility-added', tax_name: 'VAT added', tax_2_rate: 0, tax_3_rate: 0 };
  const included = { ...added, id: 'eligibility-included', tax_name: 'VAT included', tax_mode: 'inclusive' };
  await status(await request('/api/admin/branches/' + f.branch + '/tax-settings', f.token, 'PATCH', {
    revision: 0, tax_rules: [added, included], default_tax_rule_id: added.id,
  }), 200);
  const base = setup + '/sales', scope = '?branch_id=' + f.branch;
  const context = await status(await request(base + '/form-context' + scope, f.token), 200);
  const quote = body => request(base + '/quote' + scope, f.token, 'POST', body).then(response => status(response, 200));
  for (const rule of [added, included]) {
    await prepare('UPDATE products SET price_cents=? WHERE id IN (?,?)', rule.tax_mode === 'inclusive' ? 110 : 100, f.product, excludedId).run();
    const body = { branch_id: f.branch, profile_id: null, sale_type: 'take_away', posting_date: context.business_date,
      apply_tax: true, tax_rule_id: rule.id, bill_discount: { percent_bps: 1000 },
      lines: [
        { product_id: excludedId, line_key: 'restricted', quantity: 1, allow_discount: 1 },
        { ...f.line, line_key: 'fixed-discount', discount_minor: 2000 },
        { ...f.line, line_key: 'percentage-discount', discount_bps: 1000 },
        { ...f.line, line_key: 'eligible' },
      ],
      payments: [{ id: randomUUID(), ...f.tender(5000), payment_date: context.business_date }],
    };
    const initial = await quote(body);
    assert.equal(initial.lines[0].allow_discount, 0, 'catalog eligibility cannot be overridden by the request');
    assert.deepEqual(initial.lines.map(line => line.discount_minor), [0, 2000, 1000, 0]);
    assert.equal(initial.bill_discount_base_minor, 10000, rule.tax_mode);
    assert.equal(initial.totals.discount_minor, 4000, '3000 item discounts plus 1000 on the only eligible item');
    assert.equal(initial.totals.tax_minor, 3600);
    assert.equal(initial.totals.total_minor, 39600);
    assert.equal(initial.balance_minor, 34600);
    const capped = await quote({ ...body, bill_discount: { amount_minor: 50000 } });
    assert.equal(capped.totals.discount_minor, 13000, 'bill discount is capped to the eligible 10000 subtotal');
    assert.equal(capped.totals.tax_minor, 2700);
    assert.equal(capped.totals.total_minor, 29700);
    let sale = await status(await request(base + scope, f.token, 'POST', { ...body, expected_total_minor: 39600 }, randomUUID()), 201);
    assert.equal(sale.total_minor, 39600);
    assert.equal(sale.balance_minor, 34600);
    const fixedBody = { ...body, payments: [], bill_discount: { amount_minor: 2500 } };
    const fixed = await quote({ ...fixedBody, sale_id: sale.id });
    assert.equal(fixed.bill_discount_base_minor, 10000);
    assert.equal(fixed.totals.discount_minor, 5500);
    assert.equal(fixed.totals.tax_minor, 3450);
    assert.equal(fixed.totals.total_minor, 37950);
    assert.equal(fixed.balance_minor, 32950);
    sale = await status(await request(base + '/' + sale.id + '/form', f.token, 'PATCH', {
      ...fixedBody, revision: sale.revision, expected_total_minor: 37950,
    }, randomUUID()), 200);
    const reopened = await status(await request(base + '/' + sale.id + '/form', f.token), 200);
    assert.deepEqual(reopened.lines.map(line => line.discount_minor), [0, 2000, 1000, 0]);
    assert.equal(reopened.lines[0].allow_discount, 0);
    assert.equal(reopened.tax_minor, 3450);
    assert.equal(reopened.balance_minor, 32950);
    const allDiscounted = await quote({ ...fixedBody, sale_id: sale.id,
      lines: fixedBody.lines.map(line => line.line_key === 'eligible' ? { ...line, discount_minor: 500 } : line) });
    assert.equal(allDiscounted.bill_discount_base_minor, 0);
    assert.equal(allDiscounted.totals.discount_minor, 3500, 'no bill discount when every allowed item already has an item discount');
    assert.equal(allDiscounted.totals.tax_minor, 3650);
    assert.equal(allDiscounted.totals.total_minor, 40150);
    assert.equal(allDiscounted.balance_minor, 35150);
    const restrictedOnly = await quote({ ...body, payments: [], lines: [body.lines[0]] });
    assert.equal(restrictedOnly.bill_discount_base_minor, 0);
    assert.equal(restrictedOnly.totals.discount_minor, 0);
    assert.equal(restrictedOnly.totals.total_minor, 11000);
    const roundedPercentage = await quote({ ...body, payments: [], bill_discount: { percent_bps: 10000 }, lines: [
      { ...f.line, line_key: 'tiny-percentage', quantity: 0.001, discount_bps: 1 }, body.lines[3],
    ] });
    assert.equal(roundedPercentage.lines[0].discount_minor, 0);
    assert.equal(roundedPercentage.lines[0].discount_bps, 1);
    assert.equal(roundedPercentage.bill_discount_base_minor, 10000, 'an existing percentage discount is excluded even when its amount rounds to zero');
    assert.equal(roundedPercentage.totals.discount_minor, 10000);
    assert.equal(roundedPercentage.totals.tax_minor, 1);
    assert.equal(roundedPercentage.totals.total_minor, 11);
  }
});

test('Admin sale tax-discount matrix keeps quotes, saved totals and partial balances consistent in both tax modes', async () => {
  // Each pair of prices represents the same 100.00 pretax item: 100.00 + tax
  // or 110.00/115.50 including tax. Expected amounts are hand-calculated.
  const cases = [
    { name: 'no discounts', item: {}, bill: null, off: 0, taxes: [2000, 2000, 3100, 3100, 2000] },
    { name: 'item amount', item: { discount_minor: 2000 }, bill: null, off: 2000, taxes: [1800, 1800, 2790, 3000, 2000] },
    { name: 'item percentage', item: { discount_bps: 2000 }, bill: null, off: 2000, taxes: [1800, 1800, 2790, 3000, 2000] },
    { name: 'bill amount', item: {}, bill: { amount_minor: 2000 }, off: 2000, taxes: [1800, 1800, 2790, 3000, 2000] },
    { name: 'bill percentage', item: {}, bill: { percent_bps: 1000 }, off: 2000, taxes: [1800, 1800, 2790, 3000, 2000] },
    { name: 'item amount and bill percentage', item: { discount_minor: 2000 }, bill: { percent_bps: 1000 }, off: 3000, taxes: [1700, 1700, 2635, 2950, 2000] },
    { name: 'item percentage and bill amount', item: { discount_bps: 2000 }, bill: { amount_minor: 2000 }, off: 4000, taxes: [1600, 1600, 2480, 2900, 2000] },
    { name: 'bill amount capped to eligible items', item: { discount_minor: 2000 }, bill: { amount_minor: 50000 }, off: 12000, taxes: [800, 800, 1240, 2500, 2000] },
    { name: 'full item and bill discounts', item: { discount_bps: 10000 }, bill: { percent_bps: 10000 }, off: 20000, taxes: [0, 0, 0, 2100, 2000] },
  ];
  const simple = { ...compoundTax, tax_2_rate: 0, tax_3_rate: 0 };
  const families = [
    { name: 'tax-one-after-discount', rule: simple, included: 11000 },
    { name: 'tax-three-after-discount', rule: { ...simple, tax_1_rate: 0, tax_3_rate: 10 }, included: 11000 },
    { name: 'compound-after-discount', rule: { ...compoundTax, tax_3_rate: 0, calculate_tax_2_after_discount: true }, included: 11550 },
    { name: 'compound-mixed-discount-bases', rule: { ...compoundTax, tax_3_rate: 0, calculate_tax_1_after_discount: false, calculate_tax_2_after_discount: true }, included: 11550 },
    { name: 'tax-before-discount', rule: { ...simple, calculate_tax_1_after_discount: false }, included: 11000 },
  ];
  for (const currency of ['USD', 'KHR']) {
    const f = await saleTypeFixture('tax-discount-matrix-' + currency.toLowerCase());
    let paymentType = f.settings.payment_types[0].id;
    if (currency === 'KHR') {
      await prepare("UPDATE businesses SET currency='KHR',secondary_exchange_rate='0.00025' WHERE id=?", f.business).run();
      paymentType = (await adminWrite('/payment-types', 'POST', { name: 'Matrix KHR', payment_type_group: 'Cash', currency: 'KHR' }, 201, f.token)).id;
    }
    const rules = families.flatMap(family => ['exclusive', 'inclusive'].map(mode => ({ ...family.rule, id: family.name + '-' + mode, tax_name: family.name + ' ' + mode, tax_mode: mode })));
    await status(await request('/api/admin/branches/' + f.branch + '/tax-settings', f.token, 'PATCH', { revision: 0, tax_rules: rules, default_tax_rule_id: rules[0].id }), 200);
    const base = setup + '/sales', scope = '?branch_id=' + f.branch;
    const context = await status(await request(base + '/form-context' + scope, f.token), 200);
    const quote = (body, expected = 200) => request(base + '/quote' + scope, f.token, 'POST', body).then(response => status(response, expected));
    for (const [familyIndex, family] of families.entries()) for (const mode of ['exclusive', 'inclusive']) {
      const unitMinor = mode === 'inclusive' ? family.included : 10000;
      await prepare('UPDATE products SET price_cents=? WHERE id=?', unitMinor / (currency === 'USD' ? 100 : 1), f.product).run();
      const template = { branch_id: f.branch, profile_id: null, sale_type: 'take_away', posting_date: context.business_date,
        apply_tax: true, tax_rule_id: family.name + '-' + mode };
      let saved;
      for (const scenario of cases) {
        const label = `${currency} / ${family.name} / ${mode} / ${scenario.name}`;
        const tax = scenario.taxes[familyIndex], total = 20000 - scenario.off + tax;
        const paid = scenario.name.startsWith('full') ? 0 : 5000;
        const body = { ...template, bill_discount: scenario.bill,
          lines: [{ ...f.line, line_key: 'item-off', ...scenario.item }, { ...f.line, line_key: 'bill-off' }],
          payments: paid ? [{ id: randomUUID(), payment_type_id: paymentType, currency, amount_minor: paid, payment_date: context.business_date }] : [] };
        const result = await quote(body);
        assert.equal(result.totals.subtotal_minor, 20000, label + ' subtotal');
        assert.equal(result.totals.discount_minor, scenario.off, label + ' discounts');
        assert.equal(result.totals.tax_minor, tax, label + ' tax');
        assert.equal(result.totals.tax_1_amount + result.totals.tax_2_amount + result.totals.tax_3_amount, tax, label + ' tax levels');
        assert.equal(result.totals.total_minor, total, label + ' total');
        assert.equal(result.totals.payable_minor, total, label + ' payable');
        assert.equal(result.paid_minor, paid, label + ' paid');
        assert.equal(result.balance_minor, total - paid, label + ' balance');
        assert.equal(result.payment_status, paid === total ? 'paid' : paid ? 'partially_paid' : 'unpaid', label + ' payment status');
        if (scenario.name === 'item amount and bill percentage') {
          saved = await status(await request(base + scope, f.token, 'POST', { ...body, expected_total_minor: total }, randomUUID()), 201);
          assert.equal(saved.tax_mode, mode, label);
          assert.equal(saved.discount_minor, scenario.off, label);
          assert.equal(saved.tax_minor, tax, label);
          assert.equal(saved.total_minor, total, label);
          assert.equal(saved.balance_minor, total - paid, label);
        }
        if (scenario.name === 'item percentage and bill amount') {
          const changed = { ...body, sale_id: saved.id, payments: [] };
          const edited = await quote(changed);
          assert.equal(edited.paid_minor, 5000, label + ' retained payments');
          assert.equal(edited.balance_minor, total - 5000, label + ' edited balance');
          const updated = await status(await request(base + '/' + saved.id + '/form', f.token, 'PATCH', { ...body, payments: [], revision: saved.revision, expected_total_minor: total }, randomUUID()), 200);
          const reopened = await status(await request(base + '/' + updated.id + '/form', f.token), 200);
          assert.equal(reopened.tax_minor, tax, label + ' saved tax');
          assert.equal(reopened.total_minor, total, label + ' saved total');
          assert.equal(reopened.balance_minor, total - 5000, label + ' saved balance');
          saved = updated;
        }
        if (scenario.name.startsWith('full')) await quote({ ...body, sale_id: saved.id }, 400);
      }
      if (currency === 'USD' && familyIndex < 2) {
        await prepare('UPDATE products SET price_cents=? WHERE id=?', mode === 'inclusive' ? 11 : 10, f.product).run();
        const fraction = await quote({ ...template, bill_discount: { amount_minor: 100 },
          lines: [{ ...f.line, line_key: 'fraction-item', quantity: 1.25, discount_bps: 1250 }, { ...f.line, line_key: 'fraction-bill', quantity: 0.75 }],
          payments: [{ id: randomUUID(), payment_type_id: paymentType, currency, amount_minor: 500, payment_date: context.business_date }] });
        assert.equal(fraction.totals.discount_minor, 256);
        assert.equal(fraction.totals.tax_minor, 174);
        assert.equal(fraction.totals.total_minor, 1918);
        assert.equal(fraction.balance_minor, 1418);
      }
    }
  }
});

test('Admin sale form whole-bill discounts keep whole-riel amounts and tax rounding', async () => {
  const f = await saleTypeFixture('admin-bill-khr');
  await prepare("UPDATE businesses SET currency='KHR',secondary_exchange_rate='0.00025' WHERE id=?", f.business).run();
  await prepare('UPDATE products SET price_cents=10000 WHERE id=?', f.product).run();
  const vat = { ...compoundTax, id: 'khr-vat', tax_name: 'VAT 10%', tax_2_rate: 0, tax_3_rate: 0 };
  const cash = await adminWrite('/payment-types', 'POST', { name: 'Cash KHR', payment_type_group: 'Cash', currency: 'KHR' }, 201, f.token);
  const profile = await f.profile('KHR discounts', { tax_rules: [vat], default_tax_rule_id: vat.id,
    payment_types: [...f.settings.payment_types, { id: cash.id, currency: 'KHR', allow_cash_float: false }] });
  const base = setup + '/sales', scoped = '?profile_id=' + profile.id;
  const options = await status(await request(base + '/form-options', f.token), 200);
  const context = await status(await request(base + '/form-context' + scoped, f.token), 200);
  const body = { customer_id: options.customers.find(row => row.is_walk_in).id, sale_type: 'take_away', posting_date: context.business_date,
    apply_tax: true, tax_rule_id: vat.id, lines: [{ ...f.line, line_key: 'khr-item' }], bill_discount: { amount_minor: 500 } };
  const amount = await status(await request(base + '/quote' + scoped, f.token, 'POST', body), 200);
  assert.equal(amount.totals.discount_minor, 500);
  assert.equal(amount.totals.tax_minor, 950);
  assert.equal(amount.totals.total_minor, 10450);
  body.bill_discount = { percent_bps: 2500 };
  const percent = await status(await request(base + '/quote' + scoped, f.token, 'POST', body), 200);
  assert.equal(percent.totals.discount_minor, 2500);
  assert.equal(percent.totals.tax_minor, 750);
  assert.equal(percent.balance_minor, 8250);
  const sale = await status(await request(base + scoped, f.token, 'POST', { ...body, expected_total_minor: 8250 }, randomUUID()), 201);
  assert.equal(sale.currency, 'KHR');
  assert.deepEqual(sale.bill_discount, { percent_bps: 2500, note: '' });
  assert.equal(sale.total_minor, 8250);
});

test("category ancestors independently inherit revenue groups and product series, with tenant-safe CRUD",async()=>{
 const f=await revenueFixture('category-parent-defaults'),foreign=await revenueFixture('category-parent-foreign');
 const food=(await f.create('Food')).revenue_group,drink=(await f.create('Drink')).revenue_group;
 const call=async(path,method='GET',body,expected=200,token=f.token)=>status(await request('/api/admin/'+path,token,method,body),expected);
 const series=await adminWrite('/document-series','POST',{name:'Drink codes',table_name:'products',template:'D',digits:4,reset:'continues'},201,f.token);
 const other=await adminWrite('/document-series','POST',{name:'Foreign codes',table_name:'products',template:'D',digits:4,reset:'continues'},201,foreign.token);
 const root=await call('categories','POST',{nameKm:'Drinks',defaultRevenueGroup:food.id,productCodeSeriesId:series.id},201);
 const child=await call('categories','POST',{nameKm:'Soft drinks',parentId:root.id,defaultRevenueGroup:drink.id},201);
 const leaf=await call('categories','POST',{nameKm:'Cola',parentId:child.id},201);
 const body={nameKm:'Inherited product',categoryId:leaf.id,priceCents:2};
 const first=await call('products','POST',body,201);assert.equal(first.revenueGroup,drink.id);assert.equal(first.code,'D0001');
 const saved=await prepare('SELECT code,revenue_group FROM products WHERE id=?',first.id).first();assert.equal(saved.revenue_group,drink.id);
 const childSeries=await adminWrite('/document-series','POST',{name:'Cola codes',table_name:'products',template:'C',digits:3,reset:'continues'},201,f.token);
 await call('categories/'+leaf.id,'PUT',{nameKm:'Cola',parentId:child.id,product_code_series_id:childSeries.id});
 const own=await call('products','POST',{...body,revenueGroup:food.id},201);assert.equal(own.revenueGroup,food.id);assert.equal(own.code,'C001');
 await call('categories/'+leaf.id,'PUT',{nameKm:'Keep defaults',parentId:child.id});
 assert.equal((await call('catalog')).categories.find(row=>row.id===leaf.id).productCodeSeriesId,childSeries.id);
 await call('categories/'+leaf.id,'PUT',{nameKm:'Inherit',parentId:child.id,productCodeSeriesId:null});
 assert.equal((await call('products','POST',body,201)).code,'D0002');
 for(const productCodeSeriesId of [other.id,f.settings.sale_series_id,123,false,{},'missing'])await call('categories','POST',{nameKm:'Invalid',productCodeSeriesId},400);
 await call('categories/'+root.id,'PUT',{nameKm:'Foreign',productCodeSeriesId:other.id},400);
 await call('categories/'+root.id,'PUT',{nameKm:'Cycle',parentId:leaf.id},400);
 await assert.rejects(prepare('UPDATE categories SET product_code_series_id=? WHERE id=?',other.id,child.id).run(),/CATEGORY_PRODUCT_SERIES_CHANGED/);
 await assert.rejects(prepare('UPDATE document_series SET table_name=? WHERE id=?','sales',series.id).run(),/DOCUMENT_SERIES_IN_USE/);
 await adminWrite('/document-series/'+series.id,'DELETE',undefined,409,f.token);
 await call('categories/'+root.id,'PUT',{nameKm:'Drinks',defaultRevenueGroup:food.id,productCodeSeriesId:series.id});
 assert.deepEqual(await prepare('SELECT code,revenue_group FROM products WHERE id=?',first.id).first(),saved,'Existing product snapshots do not change');
 const plain=await call('categories','POST',{nameKm:'No series',defaultRevenueGroup:food.id},201);
 assert.equal((await call('products','POST',{...body,categoryId:plain.id},201)).code,null);
 assert.ok(!(await call('catalog')).productCodeSeries.some(row=>row.id===other.id));
 await f.edit(drink.id,{enabled:false});await call('products','POST',body,400);
});

test("product numbering shares category counters, supports reset previews, skips existing codes and handles concurrent saves",async()=>{
 const f=await seriesFixture('product-series-numbering');
 const call=async(path,method='GET',body,expected=200)=>status(await request('/api/admin/'+path,f.token,method,body),expected);
 const series=await f.create({name:'Product codes',table_name:'products',template:'D',reset:'continues',digits:4});
 const root=await call('categories','POST',{nameKm:'Drinks',productCodeSeriesId:series.id,defaultRevenueGroup:'general'},201);
 const child=await call('categories','POST',{nameKm:'Soft drinks',parentId:root.id},201);
 const product=async(extra={})=>call('products','POST',{nameKm:'Numbered product',categoryId:child.id,priceCents:2,...extra},201);
 assert.equal((await product()).code,'D0001');assert.equal((await product({code:'d0002'})).code,'d0002');
 const third=await product();assert.equal(third.code,'D0003');assert.equal((await f.get(series.id)).current,3);
 async function reset(current=0){const saved=await f.get(series.id);return f.manage('/'+series.id+'/reset','POST',{revision:saved.revision,expected_current:saved.current,current});}
 const zero=await reset();assert.equal(zero.current,0);assert.equal(zero.allow_duplicate_numbers,false);assert.equal(zero.next_number,'D0004');
 assert.equal((await f.manage('/'+series.id+'?preview_current=0')).next_number,'D0004');
 assert.equal((await product()).code,'D0004');
 await prepare('DELETE FROM products WHERE id=?',third.id).run();await reset();assert.equal((await product()).code,'D0003','Reset reuses unused gaps without duplicating existing codes');
 const concurrent=await Promise.all(Array.from({length:8},()=>product()));
 assert.equal(new Set(concurrent.map(row=>row.code)).size,8);
 assert.deepEqual(concurrent.map(row=>row.code).sort(),Array.from({length:8},(_,i)=>'D'+String(i+5).padStart(4,'0')));
 assert.equal((await f.get(series.id)).current,12);
 const before=await f.get(series.id);await call('products','POST',{nameKm:'Duplicate manual',categoryId:child.id,code:'D0001',priceCents:2},409);assert.equal((await f.get(series.id)).current,before.current);
 await f.manage('/'+series.id+'/reset','POST',{revision:before.revision,expected_current:0,current:0},409);
 await reset(999999999999);await call('products','POST',{nameKm:'Exhausted',categoryId:child.id,priceCents:2},409);
 assert.equal((await f.get(series.id)).next_number,null);
 const other=await seriesFixture('product-series-other');const same=await other.create({table_name:'products',template:'D',digits:4,reset:'continues'});
 const category=await status(await request('/api/admin/categories',other.token,'POST',{nameKm:'Other drinks',defaultRevenueGroup:'general',productCodeSeriesId:same.id}),201);
 assert.equal((await status(await request('/api/admin/products',other.token,'POST',{nameKm:'Other product',categoryId:category.id,priceCents:2}),201)).code,'D0001');
});

test("category form creates Product series with catalog access, tenant validation and zero counters",async()=>{
 const f=await seriesFixture('inline-category-series'),foreign=await seriesFixture('inline-category-series-foreign');
 const endpoint='/api/admin/categories/product-code-series';
 const base={name:'Drink product codes',template:'D',digits:4,reset:'continues'};
 const call=async(body=base,expected=201,token=f.token,method='POST')=>status(await request(endpoint,token,method,method==='GET'?undefined:body),expected);
 const created=await call();
 assert.equal(created.business_id,f.business);assert.equal(created.table_name,'products');assert.equal(created.current,0);assert.equal(created.next_number,'D0001');
 const category=await status(await request('/api/admin/categories',f.token,'POST',{nameKm:'Drinks',productCodeSeriesId:created.id,defaultRevenueGroup:'general'}),201);
 const first=await status(await request('/api/admin/products',f.token,'POST',{nameKm:'Juice',categoryId:category.id,priceCents:2}),201);assert.equal(first.code,'D0001');
 const before=await prepare('SELECT count(*) AS n FROM document_series WHERE business_id=?',f.business).first('n');
 for(const body of [{...base,table_name:'sales'},{...base,table_name:null},{...base,current:1},{...base,current:'0'},{...base,business_id:foreign.business},{...base,name:''},{...base,template:'D{0000}'},{...base,template:'X'.repeat(53)},{...base,digits:0},{...base,digits:13},{...base,digits:2.5},{...base,reset:'weekly'}])await call(body,400);
 assert.equal(await prepare('SELECT count(*) AS n FROM document_series WHERE business_id=?',f.business).first('n'),before,'Rejected requests create no series');
 await call(base,401,null);await call(undefined,405,f.token,'GET');await call(base,405,f.token,'PATCH');
 // This catalog-only shortcut works without access to the Selling module or its document-series page.
 await prepare("UPDATE businesses SET disabled_control_modules_json='[\"selling\"]',disabled_control_pages_json='[\"documentSeries\"]' WHERE id=?",f.business).run();
 const owner=await call({...base,name:'Catalog series'});assert.equal(owner.table_name,'products');
 const user=f.business+'-editor';await account(user,f.business,'editor');
 const editor=(await status(await request('/api/auth/login',null,'POST',{email:emailFor(user),passwordProof:proofFor(emailFor(user)),authVersion:version}),200)).token;
 const edited=await call({...base,name:'Editor product codes',template:'E'},201,editor);assert.equal(edited.business_id,f.business);
 await call({...base,business_id:foreign.business},400,editor);
 assert.ok(!(await status(await request('/api/admin/catalog',foreign.token),200)).productCodeSeries.some(row=>row.id===edited.id));
 await prepare("UPDATE businesses SET disabled_control_pages_json='[\"catalog\"]' WHERE id=?",f.business).run();await call(base,403);await call(base,403,editor);
});

test('Working day warning and sales cutoff settings expose elapsed state and block only new sales', async () => {
  const f = await saleTypeFixture('working-day-time-limits');
  let profile = await f.profile('Timed working day', { working_day_enabled: true, cashier_shift_enabled: false });
  assert.equal(profile.config.working_day_warning_enabled, true);
  assert.equal(profile.config.working_day_warning_hours, 12);
  assert.equal(profile.config.working_day_stop_sales_enabled, true);
  assert.equal(profile.config.working_day_stop_sales_hours, 20);
  for (const changes of [
    { working_day_warning_hours: 0 }, { working_day_warning_hours: 1.5 },
    { working_day_stop_sales_hours: -1 }, { working_day_stop_sales_hours: 8761 },
    { working_day_warning_enabled: 'true' }, { working_day_stop_sales_enabled: 1 },
  ]) await f.patch(profile, changes, 400);
  profile = await f.patch(profile, { working_day_warning_enabled: false, working_day_stop_sales_enabled: false });
  assert.equal(profile.config.working_day_warning_enabled, false);
  assert.equal(profile.config.working_day_stop_sales_enabled, false);
  const token = await start(profile, f.discovery);
  assert.equal((await read(token, '/context')).working_day_limits, null);
  const day = await write(token, '/working-days', {});
  const bill = await write(token, '/sales/' + randomUUID() + '/submit', { lines: [{ ...f.line, line_key: 'before-time-limit' }] });
  let queued = await f.patch(profile, { working_day_warning_enabled: true, working_day_stop_sales_enabled: true });
  assert.ok(queued.pending_config, 'settings can be saved while the working day remains open');
  const legacyConfig = Object.fromEntries(Object.entries(queued.pending_config).filter(([key]) => !key.startsWith('working_day_warning_') && !key.startsWith('working_day_stop_sales_')));
  queued = await adminWrite('/profiles/' + profile.id, 'PATCH', { config: legacyConfig }, 200, f.token);
  assert.equal(queued.pending_config.working_day_warning_enabled, true, 'older admin clients retain new settings');
  assert.equal(queued.pending_config.working_day_stop_sales_enabled, true);
  await prepare("UPDATE working_days SET opened_at=datetime('now','-13 hours') WHERE business_id=? AND id=?", f.business, day.id).run();
  const warning = await read(token, '/context');
  assert.equal(warning.profile.config.working_day_warning_enabled, true);
  assert.equal(warning.profile.config.working_day_stop_sales_hours, 20);
  assert.equal(warning.working_day_limits.working_day_id, day.id);
  assert.equal(warning.working_day_limits.warning_due, true);
  assert.equal(warning.working_day_limits.sales_blocked, false);
  const allowed = await write(token, '/sales', { lines: [f.line] });
  await write(token, '/sales/' + allowed.id + '/cancel', { revision: allowed.revision, reason: 'Allowed before cutoff' }, 200);
  await prepare("UPDATE working_days SET opened_at=datetime('now','-21 hours') WHERE business_id=? AND id=?", f.business, day.id).run();
  const blocked = await read(token, '/context');
  assert.equal(blocked.working_day_limits.warning_due, true);
  assert.equal(blocked.working_day_limits.sales_blocked, true);
  assert.ok(blocked.working_day_limits.warning_at);
  assert.ok(blocked.working_day_limits.stop_sales_at);
  assert.equal((await write(token, '/sales', { lines: [f.line] }, 409)).code, 'WORKING_DAY_SALES_STOPPED');
  assert.equal((await write(token, '/sales/' + randomUUID() + '/submit', { lines: [f.line] }, 409)).code, 'WORKING_DAY_SALES_STOPPED');
  assert.equal((await write(token, '/sales/' + bill.id + '/submit', { revision: bill.revision, lines: [{ ...f.line, line_key: 'after-time-limit' }] }, 409)).code, 'WORKING_DAY_SALES_STOPPED');
  assert.equal((await read(token, '/sales/' + bill.id)).revision, bill.revision, 'blocked additions do not change the bill');
  const paused = await f.patch({ ...queued, config: queued.pending_config ?? queued.config }, { working_day_stop_sales_enabled: false });
  assert.equal((await read(token, '/context')).working_day_limits.sales_blocked, false);
  const permitted = await write(token, '/sales', { lines: [f.line] });
  await write(token, '/sales/' + permitted.id + '/cancel', { revision: permitted.revision, reason: 'Disabled cutoff' }, 200);
  await f.patch({ ...paused, config: paused.pending_config ?? paused.config }, { working_day_stop_sales_enabled: true });
  assert.equal((await read(token, '/context')).working_day_limits.sales_blocked, true);
  const paid = await write(token, '/sales/' + bill.id + '/checkout', { revision: bill.revision, expected_total_minor: bill.total_minor, payments: [f.tender(bill.total_minor)] }, 200);
  assert.equal(paid.status, 'paid', 'existing bills can still be settled after the cutoff');
  await write(token, '/working-days/' + day.id + '/close', {}, 200);
  assert.equal((await read(token, '/context')).working_day_limits, null);
  const next = await write(token, '/working-days', {});
  assert.equal((await read(token, '/context')).working_day_limits.sales_blocked, false);
  const fresh = await write(token, '/sales', { lines: [f.line] });
  await write(token, '/sales/' + fresh.id + '/cancel', { revision: fresh.revision, reason: 'Test complete' }, 200);
  await write(token, '/working-days/' + next.id + '/close', {}, 200);
  const disabled = await f.profile('No working day clock', { working_day_enabled: false, working_day_warning_enabled: true, working_day_stop_sales_enabled: true });
  const independent = await start(disabled, f.discovery);
  assert.equal((await read(independent, '/context')).working_day_limits, null);
  const independentBill = await write(independent, '/sales', { lines: [f.line] });
  assert.ok(independentBill.id);
});

test('Cashier Shift Overview is read only, matches native totals and isolates business and page access', async t => {
  const f = await saleTypeFixture('shift-overview');
  const paymentId = f.settings.payment_types[0].id;
  const riel = await adminWrite('/payment-types', 'POST', { name: 'Cash KHR', payment_type_group: 'Cash', currency: 'KHR' }, 201, f.token);
  const profile = await f.profile('Overview register', { working_day_enabled: true, cashier_shift_enabled: true,
    payment_types: [{ id: paymentId, currency: 'USD', allow_cash_float: true }, { id: riel.id, currency: 'KHR', allow_cash_float: true }] });
  const native = await start(profile, f.discovery);
  const day = await write(native, '/working-days', {});
  const shift = await write(native, '/cashier-shifts', { opening_cash: [f.tender(1000), { payment_type_id: riel.id, currency: 'KHR', amount_minor: 20000 }] });
  const base = '/cashier-shift-overview';
  const get = (path, token = f.token, expected = 200) => adminWrite(base + path, 'GET', undefined, expected, token);
  const measure = async path => {
    const res = await request(setup + base + path, f.token, 'GET', undefined, undefined, { 'x-test-d1-reads': '1' });
    return { body: await status(res, 200), cache: res.headers.get('x-report-cache'), reads: Number(res.headers.get('x-test-rows-read')) };
  };
  const picker = '/shift-picker?status=open&profile_id=' + profile.id;
  const firstPicker = await measure(picker);
  assert.equal(firstPicker.cache, 'MISS');
  assert.equal(firstPicker.body.records[0].id, shift.id);
  assert.ok(firstPicker.body.options.profiles.some(row => row.id === profile.id));
  const firstDetail = await measure('/shifts/' + shift.id);
  const repeatDetail = await measure('/shifts/' + shift.id);
  assert.equal(firstDetail.cache, 'MISS');
  assert.equal(repeatDetail.cache, 'HIT');
  assert.ok(repeatDetail.reads < firstDetail.reads);
  t.diagnostic(`Shift overview: ${firstDetail.reads} -> ${repeatDetail.reads} D1 rows`);
  const empty = firstDetail.body;
  assert.equal(empty.totals.revenue, 0); assert.equal(empty.totals.average, null);
  assert.equal(empty.working_day.id, day.id);
  assert.equal(empty.payments.length, 2); assert.ok(empty.payments.every(row => row.amount_minor === 0));
  assert.equal(empty.drawers.find(row => row.currency === 'USD').expected_minor, 1000);
  assert.equal(empty.drawers.find(row => row.currency === 'KHR').expected_minor, 20000);
  await write(native, '/cashier-shifts/' + shift.id + '/cash-floats', { ...f.tender(200), kind: 'cash_in', reason: 'Top up' });
  await write(native, '/cashier-shifts/' + shift.id + '/cash-floats', { ...f.tender(100), kind: 'cash_out', reason: 'Drop' });
  let bill = await write(native, '/sales', { lines: [f.line] });
  bill = await write(native, '/sales/' + bill.id + '/checkout', { revision: bill.revision, expected_total_minor: bill.total_minor, payments: [f.tender(bill.total_minor)] }, 200);
  const pending = await write(native, '/sales', { lines: [{ ...f.line, quantity: 10 }] });
  const paidDetail = await measure('/shifts/' + shift.id);
  const overview = paidDetail.body;
  const nativeReport = await read(native, '/cashier-shifts/' + shift.id + '/summary');
  assert.equal(overview.totals.revenue, nativeReport.sales[0].amount_minor);
  assert.equal(overview.totals.paid_bills, 1); assert.equal(overview.totals.average, bill.total_minor);
  assert.equal(overview.drawers.find(row => row.currency === 'USD').expected_minor, 1100 + bill.total_minor);
  assert.equal(overview.movements.length, 2); assert.ok(overview.movements.every(row => row.kind !== 'opening'));
  const warmPicker = await measure(picker);
  assert.equal(warmPicker.cache, 'HIT', 'checkout and cash movements leave the picker reusable');
  assert.deepEqual(warmPicker.body, firstPicker.body);
  assert.ok(warmPicker.reads < firstPicker.reads);
  t.diagnostic(`Shift picker across checkout: ${firstPicker.reads} -> ${warmPicker.reads} D1 rows`);
  const otherRegister = await f.profile('Second overview register', { working_day_enabled: false, cashier_shift_enabled: false });
  const otherNative = await start(otherRegister, f.discovery);
  const otherBill = await write(otherNative, '/sales', { lines: [f.line] });
  await write(otherNative, '/sales/' + otherBill.id + '/checkout', { revision: otherBill.revision,
    expected_total_minor: otherBill.total_minor, payments: [f.tender(otherBill.total_minor)] }, 200);
  const afterOtherRegister = await measure('/shifts/' + shift.id);
  assert.equal(afterOtherRegister.cache, 'MISS');
  assert.deepEqual(afterOtherRegister.body.totals, overview.totals);
  assert.deepEqual(afterOtherRegister.body.drawers, overview.drawers);
  assert.ok(afterOtherRegister.reads < paidDetail.reads);
  t.diagnostic(`Selected shift after another register's checkout: ${paidDetail.reads} -> ${afterOtherRegister.reads} D1 rows`);
  await prepare("UPDATE sale_payments SET payment_type_name='Edited tender name' WHERE sale_id=?", bill.id).run();
  const edited = await get('/shifts/' + shift.id);
  assert.equal(edited.payments.find(row => row.payment_type_id === paymentId).payment_type_name, 'Edited tender name');
  await prepare("UPDATE pos_profiles SET name='Updated overview register' WHERE id=?", profile.id).run();
  const renamed = await measure(picker);
  assert.equal(renamed.cache, 'MISS');
  assert.equal(renamed.body.records[0].profile_name, 'Updated overview register');
  assert.equal(renamed.body.options.profiles.find(p => p.id === profile.id).name, 'Updated overview register');
  await write(native, '/sales/' + bill.id + '/reverse', { reason: 'Return' });
  const voided = await get('/shifts/' + shift.id);
  assert.equal(voided.totals.revenue, 0); assert.equal(voided.totals.refunds, bill.total_minor);
  assert.equal(voided.totals.paid_bills, 1); assert.equal(voided.drawers.find(row => row.currency === 'USD').expected_minor, 1100);
  assert.ok((await get('/options')).profiles.some(row => row.id === profile.id));
  assert.equal((await get('/shifts?status=open&profile_id=' + profile.id)).records[0].id, shift.id);
  assert.equal((await get('/shifts?status=closed')).total, 0);
  assert.equal((await get('/cashier-shifts/' + shift.id + '/summary-report')).record.id, shift.id);
  assert.equal((await get('/working-days/' + day.id + '/summary-report')).record.id, day.id);
  await adminWrite(base + '/shifts/' + shift.id, 'POST', { action: 'close' }, 405, f.token);
  await get('/shifts/' + shift.id, admin, 404);
  await get('/working-days/' + day.id + '/summary-report', admin, 404);
  // The shared admin business can have its own shifts from earlier tests.
  assert.ok((await get('/shifts', admin)).records.every(row => row.id !== shift.id));
  assert.ok((await get('/shift-picker', admin)).records.every(row => row.id !== shift.id));
  await status(await request(setup + base + '/options', null), 401);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"cashierShifts\",\"workingDays\"]' WHERE id=?", f.business).run();
  assert.equal((await get('/shifts/' + shift.id)).record.id, shift.id);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[\"cashierShiftOverview\"]' WHERE id=?", f.business).run();
  await get('/options', f.token, 403); await get('/shifts/' + shift.id, f.token, 403);
  await get(picker, f.token, 403);
  await prepare("UPDATE businesses SET disabled_control_pages_json='[]' WHERE id=?", f.business).run();
  await write(native, '/sales/' + pending.id + '/cancel', { revision: pending.revision, reason: 'Cancel pending bill' }, 200);
  await closeShift(native, shift, await reconciliation(native, shift));
  const closed = await get('/shifts/' + shift.id);
  const openChoices = await measure(picker);
  assert.equal(openChoices.cache, 'MISS');
  assert.equal(openChoices.body.total, 0);
  assert.equal((await get('/shift-picker?status=closed')).records[0].id, shift.id);
  assert.ok(closed.record.closed_at);
  assert.equal(closed.drawers.find(row => row.currency === 'USD').declared_minor, 1100);
  assert.equal(closed.drawers.find(row => row.currency === 'USD').variance_minor, 0);
  for (const [path, token] of [
    [prefix + '/cashier-shifts/' + shift.id + '/summary?include_bills=true', native],
    [setup + base + '/cashier-shifts/' + shift.id + '/summary-report', f.token],
  ]) {
    const first = await request(path, token);
    await status(first, 200);
    assert.equal(first.headers.get('x-report-cache'), 'MISS');
    const repeat = await request(path, token);
    await status(repeat, 200);
    assert.equal(repeat.headers.get('x-report-cache'), 'HIT');
  }
  assert.equal((await get('/shifts?status=closed')).records[0].id, shift.id);
  await t.test('shift autocomplete searches on the server and returns at most 20 results', async () => {
    for (let index=0;index<23;index++) {
      await prepare(`INSERT INTO cashier_shifts(id,business_id,branch_id,profile_id,working_day_id,business_date,
        opened_at,opened_by,closed_at,closed_by,payment_types_json,base_currency,exchange_rate,document_number)
        SELECT ?,business_id,branch_id,profile_id,working_day_id,business_date,
          opened_at,opened_by,closed_at,closed_by,payment_types_json,base_currency,exchange_rate,?
        FROM cashier_shifts WHERE id=?`, f.business+'-lookup-'+index, 'SLOOKUP-'+String(index).padStart(4,'0'), shift.id).run();
    }
    const path='/shift-picker?status=closed&branch_id='+f.branch+'&profile_id='+profile.id+'&q=SLOOKUP';
    const first=await measure(path);
    assert.equal(first.body.page_size,20);
    assert.equal(first.body.records.length,20);
    assert.equal(first.body.total,23);
    assert.equal(first.body.has_more,true);
    assert.equal((await measure(path)).cache,'HIT');
    const next=await get(path+'&page=2');
    assert.equal(next.records.length,3);assert.equal(next.has_more,false);
    assert.equal(new Set([...first.body.records,...next.records].map(row=>row.id)).size,23);
    assert.equal((await get(path+'&page_size=100')).records.length,20);
    assert.equal((await get(path.replace('q=SLOOKUP','q=SLOOKUP-0007'))).records.length,1);
    assert.equal((await get(path.replace('q=SLOOKUP','q=SLOOKUP%25'))).total,0,'percent is literal, not a wildcard');
    assert.equal((await get(path.replace('q=SLOOKUP','q=SLOOKUP_'))).total,0,'underscore is literal, not a wildcard');
    assert.equal((await get(path.replace('q=SLOOKUP','q=Updated%20overview'))).total,24);
    const [year,month,date]=first.body.records[0].business_date.split('-');
    assert.equal((await get(path.replace('q=SLOOKUP','q='+encodeURIComponent(`${date}/${month}/${year}`)))).total,24);
    assert.equal((await get(path.replace('status=closed','status=open'))).total,0);
    assert.equal((await get('/shift-picker?q=SLOOKUP',admin)).total,0);
    await get('/shift-picker?q='+('x'.repeat(121)),f.token,400);
  });
});


test('POS profile Telegram settings encrypt credentials and expose them only through selected-profile settings', async () => {
  const f = await saleTypeFixture('profile-telegram');
  const profile = await f.profile('Telegram register');
  const token = await start(profile, f.discovery);
  const path = '/settings/telegram-notifications';
  const empty = await read(token, path);
  assert.deepEqual(empty.telegram_notifications, {chat_id:'',sale_closed:false,cashier_shift_closed:false,working_day_closed:false,has_bot_token:false,bot_token:null});
  const bot = '123456789:fixture_telegram_token_abcdefghijklmnop';
  const settings = {chat_id:'-1001234567890',bot_token:bot,sale_closed:true,cashier_shift_closed:true,working_day_closed:true};
  let saved = await f.patch(profile, {telegram_notifications:settings});
  assert.equal(saved.config.telegram_notifications.has_bot_token, true);
  assert.equal(saved.config.telegram_notifications.bot_token, undefined);
  const stored = JSON.parse(await prepare('SELECT config_json FROM pos_profiles WHERE id=?',profile.id).first('config_json')).telegram_notifications;
  assert.ok(stored.encrypted_bot_token);
  assert.ok(!JSON.stringify(stored).includes(bot));
  assert.equal(stored.bot_token, undefined);
  const assertPrivate = value => {
    assert.ok(!JSON.stringify(value).includes(bot));
    assert.ok(!JSON.stringify(value).includes(stored.encrypted_bot_token));
    assert.ok(!JSON.stringify(value).includes('encrypted_bot_token'));
  };
  assertPrivate(saved);
  assertPrivate(await adminWrite('/profiles/'+profile.id,'GET',undefined,200,f.token));
  assertPrivate(await adminWrite('/profiles','GET',undefined,200,f.token));
  assertPrivate(await read(f.discovery,'/profiles'));
  assertPrivate(await read(token,'/context'));
  assertPrivate(await status(await request(setup+'/sales/form-context?branch_id='+f.branch+'&profile_id='+profile.id,f.token),200));
  const response = await request(prefix+path,token);
  assert.equal(response.status,200);
  assert.equal(response.headers.get('cache-control'),'private, no-store');
  assert.equal((await response.json()).telegram_notifications.bot_token,bot);
  const noTelegram = {...saved.config}; delete noTelegram.telegram_notifications;
  saved = await adminWrite('/profiles/'+profile.id,'PATCH',{config:noTelegram},200,f.token);
  assert.equal((await read(token,path)).telegram_notifications.bot_token,bot,'older clients must preserve the token');
  saved = await f.patch(saved,{telegram_notifications:{...saved.config.telegram_notifications,bot_token:'  ',chat_id:'@my_channel'}});
  assert.equal((await read(token,path)).telegram_notifications.bot_token,bot,'blank token keeps saved credential');
  const rotated = '123456789:replacement_token_abcdefghijklmnop';
  saved = await f.patch(saved,{telegram_notifications:{...saved.config.telegram_notifications,bot_token:rotated}});
  assert.equal((await read(token,path)).telegram_notifications.bot_token,rotated);
  saved = await f.patch(saved,{telegram_notifications:{chat_id:'',sale_closed:false,cashier_shift_closed:false,working_day_closed:false,bot_token:null}});
  assert.equal(saved.config.telegram_notifications.has_bot_token,false);
  assert.equal((await read(token,path)).telegram_notifications.bot_token,null);
});

test('POS profile Telegram validation rejects incomplete and malformed settings without altering saved credentials', async () => {
  const f = await saleTypeFixture('profile-telegram-validation');
  const profile = await f.profile('Validate Telegram');
  for (const settings of [null,[],false,'bad',{sale_closed:true},{cashier_shift_closed:true,chat_id:'-123'},{working_day_closed:true,bot_token:'123456789:valid_fixture_token_abcdefghijklmnop'},
    {bot_token:123},{bot_token:'invalid'},{chat_id:123},{chat_id:'https://example.com/chat'},
    {chat_id:'-1'.repeat(100)},{sale_closed:1},{cashier_shift_closed:'true'},{working_day_closed:null},{encrypted_bot_token:'spoof'}]) {
    await f.patch(profile,{telegram_notifications:settings},400);
  }
  assert.equal(JSON.parse(await prepare('SELECT config_json FROM pos_profiles WHERE id=?',profile.id).first('config_json')).telegram_notifications.encrypted_bot_token,null);
  const bot = '123456789:valid_fixture_token_abcdefghijklmnop';
  const saved = await f.patch(profile,{telegram_notifications:{bot_token:bot,chat_id:'-10012345',sale_closed:true}});
  await f.patch(saved,{telegram_notifications:{bot_token:null}},400);
  await f.patch(saved,{telegram_notifications:{chat_id:''}},400);
  const token=await start(profile,f.discovery);
  assert.equal((await read(token,'/settings/telegram-notifications')).telegram_notifications.bot_token,bot);
});

test('POS profile Telegram access remains tenant and profile scoped and updates immediately during open POS activity', async () => {
  const f=await saleTypeFixture('profile-telegram-scope'),foreign=await saleTypeFixture('profile-telegram-foreign');
  const profile=await f.profile('Scope register'),other=await f.profile('Other register');
  const native=await start(profile,f.discovery),otherNative=await start(other,f.discovery);
  const foreignProfile=await foreign.profile('Foreign register'),foreignNative=await start(foreignProfile,foreign.discovery);
  const bot='123456789:scoped_fixture_token_abcdefghijklmnop';
  const sale=await write(native,'/sales',{lines:[f.line]});
  const before=(await adminWrite('/profiles/'+profile.id,'GET',undefined,200,f.token)).version;
  const queued=await f.patch(profile,{table_mode:'optional',telegram_notifications:{bot_token:bot,chat_id:'-123456',sale_closed:true}});
  assert.equal(queued.config.table_mode,'disabled');
  assert.equal(queued.pending_config.table_mode,'optional');
  assert.equal(queued.config.telegram_notifications.sale_closed,true);
  assert.equal(queued.pending_config.telegram_notifications.has_bot_token,true);
  assert.ok(queued.version>before,'settings changes must invalidate profile caches');
  assert.equal((await read(native,'/settings/telegram-notifications')).telegram_notifications.bot_token,bot);
  assert.equal((await read(otherNative,'/settings/telegram-notifications')).telegram_notifications.bot_token,null);
  assert.equal((await read(foreignNative,'/settings/telegram-notifications?profile_id='+profile.id)).telegram_notifications.bot_token,null);
  await adminWrite('/profiles/'+profile.id,'GET',undefined,404,foreign.token);
  await adminWrite('/profiles/'+profile.id,'PATCH',{config:queued.config},404,foreign.token);
  await read(f.discovery,'/settings/telegram-notifications',403);
  await status(await request(prefix+'/settings/telegram-notifications',null),401);
  await write(native,'/settings/telegram-notifications',{},405,randomUUID(),'POST');
  const staff=f.business+'-staff'; await account(staff,f.business,'editor');
  const staffDiscovery=await login(staff,f.business);
  await read(staffDiscovery,'/profiles');
  await status(await request(prefix+'/sessions',staffDiscovery,'POST',{profile_id:profile.id}),404);
  await prepare('INSERT INTO pos_profile_grants(business_id,profile_id,user_id) VALUES (?,?,?)',f.business,profile.id,staff).run();
  const staffNative=await start(profile,staffDiscovery);
  assert.equal((await read(staffNative,'/settings/telegram-notifications')).telegram_notifications.bot_token,bot,'assigned register staff can send close notifications');
  const staffAdmin=(await status(await request('/api/auth/login',null,'POST',{email:emailFor(staff),passwordProof:proofFor(emailFor(staff)),authVersion:version}),200)).token;
  await adminWrite('/profiles/'+profile.id,'PATCH',{config:queued.config},403,staffAdmin);
  await write(native,'/sales/'+sale.id+'/checkout',{revision:sale.revision,expected_total_minor:sale.total_minor,payments:[f.tender(sale.total_minor)]},200);
  assert.equal((await read(native,'/settings/telegram-notifications')).telegram_notifications.bot_token,bot,'promotion must retain credentials');
});


async function documentTagFixture(name){
  const f=await saleTypeFixture(name);
  const call=async(path='',method='GET',body,expected=200,token=f.token)=>status(await request('/api/admin/tags'+path,token,method,body),expected);
  const create=async(name,color='#3B82F6')=>call('','POST',{name,color,revision:(await call()).revision},201);
  const change=async(tag,body,method='PATCH',expected=200)=>call('/'+tag.id,method,{...body,revision:(await call()).revision},expected);
  const assign=async(table,id,tagIds,expected=200,token=f.token)=>status(await request('/api/admin/document-tags/'+table+'/'+id,token,'PUT',{tag_ids:tagIds}),expected);
  const assigned=async(table,id,expected=200,token=f.token)=>status(await request('/api/admin/document-tags/'+table+'/'+id,token),expected);
  return {...f,call,create,change,assign,assigned};
}

test('shared document tags CRUD preserves other business JSON and validates colors, revisions and tenant boundaries',async()=>{
  const f=await documentTagFixture('document-tags-crud'),other=await documentTagFixture('document-tags-crud-other');
  const before=JSON.parse(await prepare('SELECT selling_settings_json FROM businesses WHERE id=?',f.business).first('selling_settings_json'));
  assert.deepEqual((await f.call()).tags,[]);
  const old=(await f.call()).revision,created=await f.create('Spicy','#ef4444');
  const tag=created.tag;assert.equal(tag.color,'#EF4444');
  await f.call('','POST',{name:'Late',color:'#000000',revision:old},409);
  for(const body of [{name:'SPICY',color:'#00FF00'},{name:'',color:'#00FF00'},{name:'Invalid',color:'red'},{name:'Invalid',color:'#fff'},{name:'Invalid',color:'url(javascript:alert(1))'},{name:'Foreign',business_id:other.business}])
    await f.call('','POST',{...body,revision:(await f.call()).revision},400);
  await f.call('/'+tag.id,'GET',undefined,404,other.token);
  await f.call('/'+tag.id,'PATCH',{name:'Foreign',revision:(await other.call()).revision},404,other.token);
  const after=JSON.parse(await prepare('SELECT selling_settings_json FROM businesses WHERE id=?',f.business).first('selling_settings_json'));delete after.tags;assert.deepEqual(after,before);
  assert.equal((await f.change(tag,{name:'Hot',color:'#22C55E'})).tag.name,'Hot');
  assert.equal((await f.change(tag,{},'DELETE')).deleted,true);
  assert.deepEqual((await f.call()).tags,[]);
});

test('document tags assign multiple tags to products, customers and sales using tenant-safe deduplicated assignments',async()=>{
  const f=await documentTagFixture('document-tags-links'),other=await documentTagFixture('document-tags-links-other');
  const a=(await f.create('Featured')).tag,b=(await f.create('Popular','#FACC15')).tag,foreign=(await other.create('Private')).tag;
  const profile=await f.profile('Tagged sales'),native=await start(profile,f.discovery);
  const sale=await write(native,'/sales',{lines:[f.line]});
  const customer=await adminWrite('/customers','POST',{name:'Tag customer'},201,f.token);
  for(const [table,id] of [['products',f.product],['pos_customers',customer.id],['sales',sale.id]]){
    assert.deepEqual((await f.assign(table,id,[a.id,b.id,a.id])).tag_ids,[a.id,b.id]);
    await f.assign(table,id,[a.id,b.id]);
    assert.equal(await prepare('SELECT COUNT(*) AS n FROM document_tags WHERE business_id=? AND table_name=? AND document_id=?',f.business,table,id).first('n'),2);
    await f.assign(table,id,[foreign.id],400);
    await f.assigned(table,id,404,other.token);
    await f.assign(table,id,[foreign.id],404,other.token);
  }
  for(const ids of [null,'bad',[123],['missing'],Array.from({length:51},()=>a.id)])await f.assign('products',f.product,ids,400);
  await f.assign('users',f.owner,[a.id],400);
  await f.assign('products',other.product,[a.id],404);
  await f.assign('products',f.product,[a.id]);
  assert.equal((await f.assigned('products',f.product)).tags[0].name,'Featured');
  await f.change(a,{color:'#16A34A',name:'Recommended'});
  assert.equal((await f.assigned('products',f.product)).tags[0].color,'#16A34A');
  await f.change(a,{enabled:false});
  await f.assign('products',f.product,[a.id]);
  await f.assign('products',other.product,[a.id],404);
  await f.change(a,{},'DELETE',409);
  await f.assign('products',f.product,[]);
  await f.assign('products',f.product,[a.id],400);
  await f.assign('pos_customers',customer.id,[]);await f.assign('sales',sale.id,[]);
  assert.equal((await f.change(a,{},'DELETE')).deleted,true);
});

test('product create, edit and catalog APIs round trip colored tags atomically and retain tags for older clients',async()=>{
  const f=await documentTagFixture('document-tags-products');
  const tag=(await f.create('New','#9333EA')).tag;
  const category=await prepare('SELECT category_id FROM products WHERE id=?',f.product).first('category_id');
  const body={nameKm:'Tagged product',code:'TAG-001',categoryId:category,revenueGroup:'general',priceCents:2,tagIds:[tag.id,tag.id]};
  const created=await status(await request('/api/admin/products',f.token,'POST',body),201);
  assert.deepEqual(created.tagIds,[tag.id]);assert.equal(created.tags[0].color,'#9333EA');
  const catalog=async()=>status(await request('/api/admin/catalog?productId='+created.id,f.token),200);
  assert.equal((await catalog()).tags[0].id,tag.id);assert.deepEqual((await catalog()).products[0].tagIds,[tag.id]);
  const legacy={...body};delete legacy.tagIds;
  await status(await request('/api/admin/products/'+created.id,f.token,'PUT',legacy),200);
  assert.deepEqual((await catalog()).products[0].tagIds,[tag.id]);
  await status(await request('/api/admin/products/'+created.id,f.token,'PUT',{...legacy,nameKm:'Must rollback',tagIds:['missing']}),400);
  assert.equal((await catalog()).products[0].nameKm,'Tagged product');
  await status(await request('/api/admin/products',f.token,'POST',{...body,code:'TAG-FAILED',tagIds:['missing']}),400);
  assert.equal(await prepare("SELECT COUNT(*) AS n FROM products WHERE business_id=? AND code='TAG-FAILED'",f.business).first('n'),0);
  await f.change(tag,{enabled:false});
  await status(await request('/api/admin/products/'+created.id,f.token,'PUT',{...legacy,tagIds:[tag.id]}),200);
  const cleared=await status(await request('/api/admin/products/'+created.id,f.token,'PUT',{...legacy,tagIds:[]}),200);
  assert.deepEqual(cleared.tagIds,[]);assert.deepEqual((await catalog()).products[0].tags,[]);
});

test('document tag database guards reject cross-tenant documents and tags, and clean up deleted documents',async()=>{
  const f=await documentTagFixture('document-tags-db'),other=await documentTagFixture('document-tags-db-other');
  const tag=(await f.create('DB safe')).tag,foreign=(await other.create('Foreign')).tag;
  for(const [business,table,doc,id] of [[f.business,'products',other.product,tag.id],[f.business,'products',f.product,foreign.id],[f.business,'products','missing',tag.id],[f.business,'users',f.owner,tag.id]])
    await assert.rejects(prepare('INSERT INTO document_tags(business_id,table_name,document_id,tag_id) VALUES (?,?,?,?)',business,table,doc,id).run(),/DOCUMENT_TAG_INVALID|CHECK constraint/);
  await f.assign('products',f.product,[tag.id]);
  await assert.rejects(prepare('UPDATE document_tags SET document_id=? WHERE business_id=?',other.product,f.business).run(),/DOCUMENT_TAG_INVALID/);
  await assert.rejects(prepare("UPDATE businesses SET selling_settings_json=json_set(selling_settings_json,'$.tags',json('[]')) WHERE id=?",f.business).run(),/DOCUMENT_TAG_REFERENCED/);
  await assert.rejects(prepare('UPDATE products SET business_id=? WHERE id=?',other.business,f.product).run(),/DOCUMENT_TAG_REFERENCED|PRODUCT_REVENUE_GROUP_CHANGED|TENANT_REFERENCE_INVALID/);
  assert.equal(await prepare('SELECT business_id FROM products WHERE id=?',f.product).first('business_id'),f.business);
  await prepare('DELETE FROM products WHERE business_id=? AND id=?',f.business,f.product).run();
  assert.equal(await prepare('SELECT COUNT(*) AS n FROM document_tags WHERE business_id=?',f.business).first('n'),0);
  const customer=await adminWrite('/customers','POST',{name:'Delete tags'},201,f.token);await f.assign('pos_customers',customer.id,[tag.id]);
  await prepare('DELETE FROM pos_customers WHERE business_id=? AND id=?',f.business,customer.id).run();
  assert.equal(await prepare('SELECT COUNT(*) AS n FROM document_tags WHERE business_id=?',f.business).first('n'),0);
});

test('document tags respect role and page visibility',async()=>{
  const f=await documentTagFixture('document-tags-access'),tag=(await f.create('Access')).tag;
  const staff=f.business+'-editor';await account(staff,f.business,'editor');
  const staffToken=(await status(await request('/api/auth/login',null,'POST',{email:emailFor(staff),passwordProof:proofFor(emailFor(staff)),authVersion:version}),200)).token;
  await f.call('','GET',undefined,200,staffToken);
  await f.call('','POST',{name:'Denied',revision:(await f.call()).revision},403,staffToken);
  await f.assign('products',f.product,[tag.id],200,staffToken);
  const access=await status(await request('/api/admin/workspace-access',staffToken),200);assert.ok(!access.accessibleControlPages.includes('tags'));
  await prepare('UPDATE businesses SET disabled_control_pages_json=? WHERE id=?',JSON.stringify(['tags']),f.business).run();
  await f.call('','GET',undefined,200);await f.call('/'+tag.id,'PATCH',{name:'Denied',revision:(await f.call()).revision},403);
  await prepare('UPDATE businesses SET disabled_control_pages_json=? WHERE id=?',JSON.stringify(['catalog']),f.business).run();
  await f.assign('products',f.product,[],403);
  await status(await request('/api/admin/tags',null),401);
});


test('catalog tag filter matches any selected tag before pagination and combines category, revenue, search and status filters',async()=>{
  const f=await documentTagFixture('catalog-tag-filter');
  const a=(await f.create('Food')).tag,b=(await f.create('Popular','#FACC15')).tag;
  const category=await prepare('SELECT category_id FROM products WHERE id=?',f.product).first('category_id');
  const otherCategory=await status(await request('/api/admin/categories',f.token,'POST',{nameKm:'Other',defaultRevenueGroup:'general'}),201);
  const create=async(code,tagIds,extra={})=>status(await request('/api/admin/products',f.token,'POST',{nameKm:code,code,categoryId:category,revenueGroup:'general',priceCents:2,tagIds,...extra}),201);
  const pa=await create('TAG-A',[a.id]),pab=await create('TAG-AB',[a.id,b.id],{isAvailable:false}),pb=await create('TAG-B',[b.id]),outside=await create('TAG-OUTSIDE',[a.id],{categoryId:otherCategory.id});
  await create('TAG-NONE',[]);
  const groups=await adminWrite('/revenue-groups','GET',undefined,200,f.token);
  const revenue=(await adminWrite('/revenue-groups','POST',{revision:groups.revision,name:'Secondary'},201,f.token)).revenue_group;
  await prepare('UPDATE products SET revenue_group=? WHERE id=?',revenue.id,pb.id).run();
  const get=async(params={},expected=200)=>status(await request('/api/admin/catalog?'+new URLSearchParams(params),f.token),expected);
  const ids=result=>result.products.map(row=>row.id).sort();
  const chosen=[a.id,b.id].join(',');
  const all=await get({tagIds:chosen});assert.equal(all.pagination.total,4);assert.deepEqual(ids(all),[pa.id,pab.id,pb.id,outside.id].sort());
  assert.equal(all.products.filter(row=>row.id===pab.id).length,1,'multiple matching assignments must not duplicate the product');
  const first=await get({tagIds:chosen,pageSize:'1',page:'1'}),second=await get({tagIds:chosen,pageSize:'1',page:'2'});
  assert.equal(first.pagination.total,4);assert.equal(first.products.length,1);assert.equal(second.products.length,1);assert.notEqual(first.products[0].id,second.products[0].id);
  const matches=await get({tagIds:chosen,ids:'matches',pageSize:'1'});assert.deepEqual(matches.productIds.sort(),[pa.id,pab.id,pb.id,outside.id].sort());
  assert.deepEqual(ids(await get({tagIds:chosen,categoryId:category})),[pa.id,pab.id,pb.id].sort());
  assert.deepEqual(ids(await get({tagIds:chosen,categoryId:category,filter:'published'})),[pa.id,pb.id].sort());
  assert.deepEqual(ids(await get({tagIds:chosen,categoryId:category,filter:'published',revenueGroup:'general'})),[pa.id]);
  assert.deepEqual(ids(await get({tagIds:chosen,query:'TAG-AB',filter:'unpublished'})),[pab.id]);
  assert.deepEqual(ids(await get({tagIds:chosen,categoryId:category,revenueGroup:revenue.id})),[pb.id]);
  assert.equal((await get({tagIds:chosen,query:'does-not-exist'})).pagination.total,0);
  assert.equal((await get({tagIds:[a.id,a.id].join(',')})).pagination.total,3);
  const repeated=await status(await request('/api/admin/catalog?tagIds='+a.id+'&tagIds='+b.id,f.token),200);assert.equal(repeated.pagination.total,4);
  assert.equal((await get({tagIds:''})).pagination.total,(await get()).pagination.total,'empty selection clears the filter');
  await f.change(b,{enabled:false});
  const retired=await get({tagIds:b.id});assert.equal(retired.pagination.total,2);assert.equal(retired.tags.find(tag=>tag.id===b.id).enabled,false);
});

test('catalog tag filter validates query IDs and isolates business and document table assignments',async()=>{
  const f=await documentTagFixture('catalog-tag-filter-scope'),other=await documentTagFixture('catalog-tag-filter-other');
  const own=(await f.create('Local')).tag,customerOnly=(await f.create('Customer only')).tag,foreign=(await other.create('Foreign')).tag;
  await f.assign('products',f.product,[own.id]);await other.assign('products',other.product,[foreign.id]);
  await prepare('INSERT INTO pos_customers(id,business_id,name) VALUES (?,?,?)',f.product,f.business,'Shared document ID').run();
  await f.assign('pos_customers',f.product,[customerOnly.id]);
  const get=async(value,expected=200)=>status(await request('/api/admin/catalog?'+new URLSearchParams({tagIds:value}),f.token),expected);
  assert.equal((await get(customerOnly.id)).pagination.total,0,'customer tags cannot match products with the same document ID');
  assert.equal((await get(foreign.id)).pagination.total,0);assert.equal((await get('missing')).pagination.total,0);
  assert.deepEqual((await get([own.id,foreign.id].join(','))).products.map(row=>row.id),[f.product]);
  const matches=await status(await request('/api/admin/catalog?'+new URLSearchParams({tagIds:foreign.id,ids:'matches'}),f.token),200);assert.deepEqual(matches.productIds,[]);
  for(const value of ['bad id',"x'); DROP TABLE products;--",'x'.repeat(81),Array.from({length:51},()=>own.id).join(',')])await get(value,400);
  assert.equal(await prepare('SELECT COUNT(*) AS n FROM products WHERE business_id=?',f.business).first('n'),1);
  await status(await request('/api/admin/catalog?tagIds='+own.id,null),401);
});
