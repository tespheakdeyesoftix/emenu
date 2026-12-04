import { branchResetOptions, businessResetOptions, type ResetBackup, type ResetOptions, type ResetProfile } from "../../../shared/businessReset";
import type { Env } from "./index";
import { captureWebhook } from "./webhookEvents";
import { resetNumberingTargets } from "./businessResetNumbering";

const encoder = new TextEncoder();
const maxChunkBytes = 750_000;
const maxRawRowBytes = 250_000;
const maxBackupBytes = 16_000_000;
const maxTableRows = 25_000;
const backupDurationMs = 15 * 60_000;
const own = "business_id=?1";
const branchOnly = `${own} AND branch_id=?2`;
const sourceOrders = "SELECT id FROM orders";
const sourceBookings = "SELECT id FROM bookings";
const quote = (name: string) => '"' + name.replaceAll('"', '""') + '"';
const fail = (status: number, error: string, code?: string) => ({ ok: false as const, status, error, code });
const success = <T>(data: T) => ({ ok: true as const, data });

type Target = { name: string; where: string; backupOnly?: boolean };
type SnapshotChunk = { query: string; content: string };
type Snapshot = Target & { columns: string[]; chunks: SnapshotChunk[]; count: number; tail: string };
type ChunkResult = { count: number; bytes: number; lastRowid: string | null; content: string | null };

function targetsFor(scope: string, selections: Set<unknown>, profileId: string) {
  const selected = (key: string) => selections.has(key);
  const targets: Target[] = [];
  const add = (name: string, where = own, backupOnly = false) => targets.push({ name, where, backupOnly });
  const resetScope = scope === "business" ? own : branchOnly;
  const profileScope = `${resetScope}${profileId ? " AND profile_id=?3" : ""}`;
  const workingDays = selected("workingDays");
  const cashierShifts = selected("cashierShifts") || workingDays;
  const dayIds = `SELECT id FROM working_days WHERE ${resetScope}`;
  // Days belong to a branch. A profile reset may remove only days used by that
  // profile and by no other profile, including closed shifts and saved bills.
  const daysWhere = profileId ? `${resetScope} AND (
    EXISTS (SELECT 1 FROM cashier_shifts s WHERE s.business_id=working_days.business_id AND s.working_day_id=working_days.id AND s.profile_id=?3)
    OR EXISTS (SELECT 1 FROM sales s WHERE s.business_id=working_days.business_id AND s.working_day_id=working_days.id AND s.profile_id=?3)
  ) AND NOT EXISTS (SELECT 1 FROM cashier_shifts s WHERE s.working_day_id=working_days.id AND s.profile_id<>?3)
    AND NOT EXISTS (SELECT 1 FROM sales s WHERE s.working_day_id=working_days.id AND s.profile_id<>?3)` : resetScope;
  const shiftsWhere = selected("cashierShifts") ? profileScope
    : `${profileScope} AND working_day_id IN (${dayIds})`;
  const shiftIds = `SELECT id FROM cashier_shifts WHERE ${shiftsWhere}`;
  const relatedSales = [];
  if (workingDays) relatedSales.push(`working_day_id IN (${dayIds})`);
  if (cashierShifts) relatedSales.push(`shift_id IN (${shiftIds})`);
  const salesWhere = selected("sales") ? profileScope : `${profileScope} AND (${relatedSales.join(" OR ")})`;
  const orders = selected("orders");
  const tables = selected("tables") || selected("tableGroups");
  const bookings = selected("bookings");
  const ordersWhere = orders ? resetScope : `${branchOnly} AND table_id IN (
    SELECT id FROM restaurant_tables WHERE ${branchOnly})`;
  const orderIds = `${sourceOrders} WHERE ${ordersWhere}`;
  const bookingIds = `${sourceBookings} WHERE ${branchOnly}`;
  const logOrders = selected("telegramLogs") ? `${sourceOrders} WHERE ${branchOnly}` : orderIds;
  const logs = selected("telegramLogs");
  const allLogs = logs && scope === "business";

  if (logs || orders || tables || bookings) {
    const sources = [];
    if (logs || orders || tables) sources.push(`(source='Order' AND source_id IN (${logOrders}))`);
    if (logs || bookings) sources.push(`(source='Booking' AND source_id IN (${bookingIds}))`);
    add("telegram_notification_deliveries", allLogs ? own : `${own} AND (${sources.join(" OR ")})`);
  }
  if (logs || orders || tables)
    add("telegram_order_deliveries", `${own} AND order_id IN (${allLogs ? `${sourceOrders} WHERE ${own}` : logOrders})`);
  if (logs || bookings)
    add("telegram_booking_deliveries", `booking_id IN (${allLogs ? `${sourceBookings} WHERE ${own}` : bookingIds})`);

  if (orders || tables) {
    add("order_products", `order_id IN (${orderIds})`);
    add("orders", ordersWhere);
  }
  if (selected("sales") || cashierShifts) {
    const saleIds = `SELECT id FROM sales WHERE ${salesWhere}`;
    // Repayment history blocks deletion; still include its (possibly empty)
    // dependency table, and the customer balances changed by charge triggers.
    add("customer_repayment_allocations", `${own} AND sale_id IN (${saleIds})`, true);
    add("customer_credit_balances", `${own} AND customer_id IN (SELECT customer_id FROM sales WHERE ${salesWhere})`, true);
    // Deleting a sale unlinks its booking and appends booking history through
    // the FK/audit triggers. Sign and export that state without deleting it.
    if (!bookings) {
      const linkedBookings = `SELECT id FROM bookings WHERE ${own} AND sale_id IN (${saleIds})`;
      add("booking_history", `booking_id IN (${linkedBookings})`, true);
      add("booking_tables", `booking_id IN (${linkedBookings})`, true);
      add("bookings", `${own} AND sale_id IN (${saleIds})`, true);
    }
    // Resolve response IDs through each table's primary key rather than walking
    // every sale for every saved command. Split and nested responses also match.
    // CROSS JOIN keeps json_tree first; SQLite may reverse an ordinary join and
    // repeatedly parse the whole response once for each candidate sale.
    const commandReference = (table: string, where: string, profiles: string) => `EXISTS (
      SELECT 1 FROM json_tree(pos_commands.response_json) response
      CROSS JOIN ${table}
      WHERE response.type='text' AND ${table}.id=response.atom AND (${where}) AND (${profiles})
    )`;
    const commands = [commandReference("sales", salesWhere, "sales.profile_id=pos_commands.profile_id")];
    if (cashierShifts) {
      commands.push(commandReference("cashier_shifts", shiftsWhere, "cashier_shifts.profile_id=pos_commands.profile_id"));
    }
    if (workingDays) commands.push(commandReference("working_days", daysWhere,
      `pos_commands.profile_id IN (SELECT id FROM pos_profiles WHERE ${resetScope})`));
    const commandWhere = `${own} AND (${commands.map(condition => `(${condition})`).join(" OR ")})`;
    add("pos_store_recoveries", `${own} AND EXISTS (SELECT 1 FROM pos_commands WHERE ${commandWhere}
      AND pos_commands.profile_id=pos_store_recoveries.profile_id AND pos_commands.idempotency_key=pos_store_recoveries.command_id)`);
    add("pos_commands", commandWhere);
    add("sale_invoice_shares", `${own} AND sale_id IN (${saleIds})`);
    add("pos_sale_reopens", `sale_id IN (${saleIds})`);
    add("pos_bill_splits", `root_id IN (${saleIds})`);
    add("sale_products", `sale_id IN (${saleIds})`);
    add("sale_payments", `sale_id IN (${saleIds})`);
    add("sales", salesWhere);
  }
  if (cashierShifts) {
    for (const name of ["cash_floats", "cashier_shift_closing_counts", "cashier_shift_reopens"])
      add(name, `shift_id IN (${shiftIds})`);
    add("cashier_shifts", shiftsWhere);
  }
  if (workingDays) add("working_days", daysWhere);
  if (bookings) {
    add("booking_history", `booking_id IN (${bookingIds})`);
    add("booking_tables", `booking_id IN (${bookingIds})`);
    add("bookings", branchOnly);
  }
  if (tables) add("restaurant_tables", branchOnly);
  if (selected("tableGroups")) add("table_groups", branchOnly);
  if (selected("analytics")) add("analytics_events", branchOnly);

  const products = selected("products") || selected("categories");
  const menus = selected("menus");
  if (products || menus) {
    // Follow the same parent keys as the foreign keys for rows without a branch.
    const references = [];
    if (products) references.push(`product_id IN (SELECT id FROM products WHERE ${own})`);
    if (menus) references.push(`menu_id IN (SELECT id FROM menus WHERE ${own})`);
    const assignments = `${own} AND (${references.join(" OR ")})`;
    add("menu_products", assignments);
    add("menu_product_exclusions", assignments);
  }
  if (products) {
    const productIds = `${own} AND product_id IN (SELECT id FROM products WHERE ${own})`;
    add("product_images", productIds);
    add("product_prices", productIds);
    add("products");
  }
  if (menus) add("menus");
  if (selected("categories")) add("categories");
  if (selected("banners")) add("banners");
  if (selected("qrDesigns")) add("qr_designs");
  return targets;
}

function rowidLiteral(value: string) {
  if (!/^-?\d{1,19}$/.test(value)) throw new Error("Invalid backup row position");
  return value;
}

function snapshotQuery(target: Target, columns: string[], after?: string, through?: string, limit = maxTableRows + 1) {
  // D1 limits the number of function arguments, so split wide rows into arrays.
  const groups = [];
  for (let offset = 0; offset < columns.length; offset += 32)
    groups.push(`json_array(${columns.slice(offset, offset + 32).map(quote).join(",")})`);
  const rawBytes = columns.map(column => `COALESCE(length(CAST(${quote(column)} AS BLOB)),0)`).join("+");
  return `WITH reset_rows AS MATERIALIZED (
    SELECT rowid AS position, CASE WHEN (${rawBytes})<=${maxRawRowBytes}
      THEN json_array(${groups.join(",")}) END AS value
    FROM ${target.name} WHERE (${target.where})
      ${after === undefined ? "" : `AND rowid>${rowidLiteral(after)}`}
      ${through === undefined ? "" : `AND rowid<=${rowidLiteral(through)}`}
    ORDER BY rowid LIMIT ${limit}
  )
  SELECT count(*) AS count, CAST(max(position) AS TEXT) AS lastRowid,
    COALESCE(sum(length(CAST(value AS BLOB))+1),0) AS bytes, CASE
    WHEN count(*)<=${maxTableRows} AND count(value)=count(*) AND COALESCE(sum(length(CAST(value AS BLOB))+1),0)<=${maxChunkBytes}
    THEN (SELECT json_group_array(json(value) ORDER BY position) FROM reset_rows)
  END AS content FROM reset_rows`;
}

async function readSnapshot(db: D1Database, targets: Target[], businessId: string, branchId: string, profileId: string) {
  const schemas = await db.batch<{ name: string }>(
    targets.map(({ name }) => db.prepare(`PRAGMA table_info(${name})`)),
  );
  const tables = targets.map((target, index) => {
    const columns = schemas[index].results.map(({ name }) => name);
    return { ...target, columns, chunks: [] as SnapshotChunk[], count: 0, after: undefined as string | undefined,
      limit: 128, done: false, tail: "" };
  });
  let totalBytes = 0;
  // Each round is one D1 batch. A large command history is never aggregated into
  // one oversized SQL value, and small tables finish in the first round.
  for (let round = 0; tables.some(table => !table.done); round++) {
    if (round >= 40) return null;
    const pending = tables.filter(table => !table.done);
    const queries = pending.map(table => {
      const query = snapshotQuery(table, table.columns, table.after, undefined, table.limit);
      return db.prepare(query).bind(...scopeBindings(query, businessId, branchId, profileId));
    });
    const values = await db.batch<ChunkResult>(queries);
    for (const [index, table] of pending.entries()) {
      const { count, content, bytes, lastRowid } = values[index].results[0];
      if (content === null) {
        if (table.limit === 1) return null;
        table.limit = Math.max(1, Math.floor(table.limit / 2));
        continue;
      }
      table.count += count;
      totalBytes += encoder.encode(content).length;
      if (table.count > maxTableRows || totalBytes > maxBackupBytes) return null;
      if (count) {
        if (lastRowid === null) throw new Error("Missing backup row position");
        table.chunks.push({ query: snapshotQuery(table, table.columns, table.after, lastRowid), content });
        table.after = lastRowid;
      }
      table.done = count < table.limit;
      table.tail = `NOT EXISTS (SELECT 1 FROM ${table.name} WHERE (${table.where})
        ${table.after === undefined ? "" : `AND rowid>${rowidLiteral(table.after)}`})`;
      if (!table.done) table.limit = Math.max(1, Math.min(2048, Math.floor(count * maxChunkBytes * 0.75 / Math.max(bytes, 1))));
    }
  }
  return tables;
}

function scopeBindings(sql: string, businessId: string, branchId: string, profileId: string) {
  if (sql.includes("?3")) return [businessId, branchId, profileId];
  return sql.includes("?2") ? [businessId, branchId] : [businessId];
}

async function snapshotSignature(secret: string, metadata: unknown[], snapshots: Snapshot[], signature?: string) {
  const key = await crypto.subtle.importKey("raw", encoder.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign", "verify"]);
  const manifests = [];
  for (const { name, columns, chunks, tail, backupOnly } of snapshots) {
    const hashes = [];
    for (const { query, content } of chunks) {
      const hash = await crypto.subtle.digest("SHA-256", encoder.encode(content));
      hashes.push([query, Array.from(new Uint8Array(hash), byte => byte.toString(16).padStart(2, "0")).join("")]);
    }
    manifests.push([name, columns, tail, hashes, Boolean(backupOnly)]);
  }
  const content = encoder.encode(JSON.stringify(["business-data-reset-v4", metadata,
    manifests]));
  if (signature) {
    const bytes = Uint8Array.from(signature.match(/../g) ?? [], (part) => Number.parseInt(part, 16));
    return await crypto.subtle.verify("HMAC", key, bytes, content);
  }
  const signed = await crypto.subtle.sign("HMAC", key, content);
  return Array.from(new Uint8Array(signed), (byte) => byte.toString(16).padStart(2, "0")).join("");
}

const menuOrderReference = (resettingBusinessOrders: boolean) => `EXISTS (
  SELECT 1 FROM orders WHERE menu_id IN (SELECT id FROM menus WHERE ${own})
  ${resettingBusinessOrders ? "AND business_id<>?1" : ""}
)`;

function tenantChecks(targets: Target[]) {
  const checks = [];
  for (const { name, where } of targets) {
    if (name === "sales") checks.push(`NOT EXISTS (
      SELECT 1 FROM sales WHERE reverses_sale_id IN (SELECT id FROM sales WHERE ${where})
        AND id NOT IN (SELECT id FROM sales WHERE ${where})
    )`, `NOT EXISTS (
      SELECT 1 FROM sales remaining WHERE remaining.id NOT IN (SELECT id FROM sales WHERE ${where})
        AND (remaining.split_root_id IN (SELECT id FROM sales WHERE ${where})
          OR remaining.id IN (SELECT split_root_id FROM sales WHERE ${where}))
    )`, `NOT EXISTS (
      SELECT 1 FROM sale_payments WHERE reverses_payment_id IN (
        SELECT id FROM sale_payments WHERE sale_id IN (SELECT id FROM sales WHERE ${where}))
        AND sale_id NOT IN (SELECT id FROM sales WHERE ${where})
    )`);
    const relations = name === "orders" ? [["telegram_order_deliveries", "order_id"]]
      : name === "products" ? [["product_images", "product_id"], ["product_prices", "product_id"]]
      : name === "categories" ? [["categories", "parent_id"]] : [];
    for (const [table, key] of relations) {
      checks.push(`NOT EXISTS (SELECT 1 FROM ${table} WHERE business_id<>?1
        AND ${key} IN (SELECT id FROM ${name} WHERE ${where}))`);
    }
  }
  return checks;
}

export async function businessResetOptionsFor(db: D1Database, businessId: string) {
  if (!await db.prepare("SELECT 1 FROM businesses WHERE id=?").bind(businessId).first())
    return fail(404, "Business not found");
  const [branches, profiles] = await db.batch([
    db.prepare("SELECT id,name,slug FROM branches WHERE business_id=? ORDER BY is_default DESC,name,id").bind(businessId),
    db.prepare("SELECT id,name,branch_id AS branchId,is_active AS isActive FROM pos_profiles WHERE business_id=? ORDER BY name,id").bind(businessId),
  ]);
  return success({ branches: branches.results, profiles: profiles.results } as ResetOptions);
}

export async function resetBusinessData(
  env: Env, actor: string, businessId: string, action: "backup" | "delete", input: Record<string, unknown>,
) {
  const { branchId, scope, selection, confirmation, token } = input;
  const sendDeletedWebhooks = input.sendDeletedWebhooks === true;
  const resetNamingRules = input.resetNamingRules === true;
  if (input.resetNamingRules !== undefined && typeof input.resetNamingRules !== "boolean")
    return fail(400, "Invalid naming-rule reset selection.");
  if (input.sendDeletedWebhooks !== undefined && typeof input.sendDeletedWebhooks !== "boolean")
    return fail(400, "Invalid Deleted webhook selection.");
  if (typeof branchId !== "string" || !/^[a-zA-Z0-9_-]{1,128}$/.test(branchId))
    return fail(400, "Select a valid branch");
  if (scope !== "branch" && scope !== "business") return fail(400, "Select a reset scope");
  const options = scope === "branch" ? branchResetOptions : businessResetOptions;
  if (!Array.isArray(selection) || !selection.length ||
    selection.some((value) => typeof value !== "string" || !Object.hasOwn(options, value)) ||
    new Set(selection).size !== selection.length)
    return fail(400, "Select valid data for this reset scope");
  if (typeof env.AUTH_PEPPER !== "string" || env.AUTH_PEPPER.length < 32)
    return fail(503, "Backup verification is unavailable");

  const db = env.DB;
  const branch = await db.prepare("SELECT id,name FROM branches WHERE business_id=? AND id=?")
    .bind(businessId, branchId).first<ResetBackup["branch"]>();
  if (!branch) return fail(404, "Branch does not belong to this business");
  const profileId = input.profileId ?? "";
  if (typeof profileId !== "string" || (profileId && !/^[a-zA-Z0-9_-]{1,128}$/.test(profileId)))
    return fail(400, "Select a valid POS profile");
  if (profileId && !selection.some((key) => ["sales", "cashierShifts", "workingDays"].includes(key)))
    return fail(400, "Select POS data to use a POS profile filter");
  const profile = profileId ? await db.prepare(`SELECT id,name,branch_id AS branchId FROM pos_profiles
    WHERE business_id=? AND id=? AND (?='business' OR branch_id=?)`)
    .bind(businessId, profileId, scope, branchId).first<ResetProfile>() : null;
  if (profileId && !profile) return fail(404, "POS profile does not belong to this reset scope");
  const deleting = action === "delete";
  if (deleting && confirmation !== branch.name) return fail(400, "Type the exact branch name to confirm");
  if (deleting && input.backupSaved !== true) return fail(400, "Confirm that the CSV ZIP backup was saved");
  if (deleting && scope === "business" && input.confirmBusinessWide !== true)
    return fail(400, "Confirm that this reset applies across the whole business");
  const stale = () => fail(409, "The backup expired or the data changed. Prepare and download a new backup.", "RESET_BACKUP_STALE");
  const proof = typeof token === "string" ? /^(\d{13})\.([a-f0-9]{64})$/.exec(token) : null;
  if (deleting && (!proof || Number(proof[1]) <= Date.now())) return stale();

  const selected = new Set<unknown>(selection);
  const menus = selected.has("menus");
  const remainingMenuOrders = menuOrderReference(scope === "business" && selected.has("orders"));
  const targets = targetsFor(scope, selected, profileId);
  if (resetNamingRules && !targets.some(({ name }) => name === "sales"))
    return fail(400, "Select POS sales, working days or cashier shifts to reset their naming rules.");
  const numberingChecks = resetNamingRules ? await resetNumberingTargets(db, businessId, branchId, scope, profileId, targets) : [];
  if (!numberingChecks) return fail(413, "Too many naming rules. Select a branch or POS profile and try again.");
  const sales = targets.find(({ name }) => name === "sales");
  const resettingOperations = selected.has("workingDays") || selected.has("cashierShifts");
  const commandReset = JSON.stringify({
    code: resettingOperations ? "POS_DATA_RESET" : "SALE_RESET",
    error: resettingOperations ? "This POS working day, shift or sale was cleared by an administrator."
      : "This POS sale was cleared by an administrator.",
  });
  if (sendDeletedWebhooks && !targets.some(({ name, backupOnly }) => !backupOnly && (name === "orders" || name === "bookings")))
    return fail(400, "Select a reset that removes orders or bookings to send Deleted webhooks.");
  const ownership = tenantChecks(targets);
  const blockers = menus && await db.prepare(`SELECT ${remainingMenuOrders} AS inUse`).bind(businessId).first<number>("inUse")
    ? ["Saved orders outside this reset still reference these menus."]
    : [];
  if (sales) {
    const creditHistory = `SELECT 1 FROM customer_repayment_allocations WHERE business_id=?1
      AND sale_id IN (SELECT id FROM sales WHERE ${sales.where}) LIMIT 1`;
    if (await db.prepare(creditHistory).bind(...scopeBindings(creditHistory,businessId,branchId,profileId)).first())
      blockers.push('Customer repayment history references these sales. Keep these invoices to preserve the collection audit trail.');
  }
  if (ownership.length) {
    const sql = `SELECT (${ownership.join(" AND ")}) AS valid`;
    if (!await db.prepare(sql).bind(...scopeBindings(sql, businessId, branchId, profileId)).first<number>("valid"))
      blockers.push("A related record outside this reset references the selection. Include its data in the reset or reset it first.");
  }
  if (numberingChecks.length) {
    const query = `SELECT (${numberingChecks.join(" AND ")}) AS valid`;
    if (!await db.prepare(query).bind(...scopeBindings(query, businessId, branchId, profileId)).first<number>("valid"))
      blockers.push("A naming rule is shared outside this reset or still has numbered records. Select all affected profiles/branches, or turn off naming-rule reset.");
    ownership.push(...numberingChecks);
  }
  if (deleting && blockers.length) return fail(409, blockers[0]);
  const snapshots = await readSnapshot(db, targets, businessId, branchId, profileId);
  if (!snapshots) return fail(413, "This backup is too large. Select fewer data types and try again.");
  const counts = snapshots.filter(({ backupOnly }) => !backupOnly).map(({ name, count }) => ({ name, count }));
  if (sendDeletedWebhooks && counts.reduce((total, { name, count }) =>
    total + (name === "orders" || name === "bookings" ? count : 0), 0) > 100) {
    const limit = "Deleted webhooks are limited to 100 orders and bookings combined. Turn off Deleted webhooks and prepare a fresh backup.";
    if (deleting) return fail(409, limit);
    blockers.push(limit);
  }
  const hasRows = counts.some(({ count }) => count > 0);
  const expiresAt = proof && deleting ? Number(proof[1]) : Date.now() + backupDurationMs;
  const metadata = [actor, businessId, branch, scope, profile, [...selection].sort(), expiresAt,
    ...(resetNamingRules ? ["reset-naming-rules"] : []),
    ...(sendDeletedWebhooks ? ["send-deleted-webhooks"] : [])];
  if (!deleting) {
    const backup: ResetBackup = {
      branch, profile, expiresAt, blockers,
      token: hasRows && !blockers.length
        ? `${expiresAt}.${await snapshotSignature(env.AUTH_PEPPER, metadata, snapshots)}` : null,
      tables: snapshots.map(({ name, columns, chunks, backupOnly }) => ({
        name, columns, ...(backupOnly ? { backupOnly: true } : {}),
        rows: chunks.flatMap(({ content }) => (JSON.parse(content) as (string | number | null)[][][]).map((row) => row.flat())),
      })),
    };
    return success(backup);
  }
  if (!hasRows || !await snapshotSignature(env.AUTH_PEPPER, metadata, snapshots, proof![2]) || Date.now() >= expiresAt)
    return stale();

  // The provisional audit row and every chunk check run in the same transaction.
  // A mismatch removes only this new audit row; all subsequent writes then do
  // nothing. This avoids D1's per-value, SQL-length and bound-parameter limits.
  const auditId = `aud_${crypto.randomUUID().replaceAll("-", "")}`;
  const checks = [...ownership, ...snapshots.map(({ tail }) => tail)];
  const guarded = "EXISTS (SELECT 1 FROM super_admin_audit_log WHERE id=?4 AND business_id=?1)";
  const audit = db.prepare(`INSERT INTO super_admin_audit_log (id,actor_email,action,business_id,details_json)
    SELECT ?4,?5,'business.data_reset',?1,?6
    WHERE EXISTS (SELECT 1 FROM branches WHERE business_id=?1 AND id=?2 AND name=?7 COLLATE BINARY)
    ${profile ? `AND EXISTS (SELECT 1 FROM pos_profiles WHERE business_id=?1 AND id=?3
      AND name=json_extract(?6,'$.profile.name') COLLATE BINARY AND branch_id=json_extract(?6,'$.profile.branchId'))` : ""}
    ${menus ? `AND NOT ${remainingMenuOrders}` : ""}`).bind(businessId, branchId, profileId, auditId, actor,
    JSON.stringify({ branchId, branchName: branch.name, scope, profile, selection, tables: counts,
      ...(resetNamingRules ? { resetNamingRules } : {}),
      ...(sendDeletedWebhooks ? { sendDeletedWebhooks } : {}) }),
    branch.name);
  const verifyChecks = checks.map(check => db.prepare(`DELETE FROM super_admin_audit_log WHERE id=?4 AND business_id=?1
    AND NOT (${check})`).bind(businessId, branchId, profileId, auditId));
  const verifyChunks = snapshots.flatMap(({ chunks }) => chunks.map(({ query, content }) =>
    db.prepare(`DELETE FROM super_admin_audit_log WHERE id=?4 AND business_id=?1
      AND (?5 IS NOT (SELECT content FROM (${query})))`)
      .bind(businessId, branchId, profileId, auditId, content)));
  try {
    const results = await db.batch<{ applied: number }>([
      audit,
      ...verifyChecks,
      ...verifyChunks,
      ...(sendDeletedWebhooks ? targets.flatMap(({ name, where, backupOnly }) =>
        !backupOnly && (name === "orders" || name === "bookings")
          ? [captureWebhook(db, name, "deleted", `(${where}) AND ${guarded}`, [businessId, branchId, profileId, auditId])]
          : []) : []),
      ...(sales ? [db.prepare(`UPDATE cashier_shifts SET activity_revision=activity_revision+1
        WHERE business_id=?1 AND closed_at IS NULL AND id IN (
          SELECT shift_id FROM sales WHERE ${sales.where}
        ) AND ${guarded}`).bind(businessId, branchId, profileId, auditId)] : []),
      ...snapshots.filter(({ name, backupOnly }) => name !== "pos_profiles" && !backupOnly).map(({ name, where, chunks, columns }) => {
        // Keep idempotency keys so old POS retries cannot recreate cleared records.
        const statement = name === "pos_commands"
          ? `UPDATE pos_commands SET response_status=410,response_json='${commandReset}'`
          : name === "document_series"
            ? "UPDATE document_series SET current=0,current_period='',counter_epoch=counter_epoch+1,revision=revision+1,allow_duplicate_numbers=1,updated_at=CURRENT_TIMESTAMP"
          : `DELETE FROM ${name}`;
        if ((name === "working_days" && profileId) || name === "document_series") {
          // Profile ownership is determined before deleting its shifts/sales.
          // Freeze reviewed IDs so that deleting those references cannot change it.
          const ids = chunks.flatMap(({ content }) => (JSON.parse(content) as (string | number | null)[][][])
            .map((row) => row.flat()[columns.indexOf("id")]));
          return db.prepare(`${statement} WHERE ${own} AND id IN (SELECT value FROM json_each(?5)) AND ${guarded}`)
            .bind(businessId, branchId, profileId, auditId, JSON.stringify(ids));
        }
        return db.prepare(`${statement} WHERE (${where}) AND ${guarded}`).bind(businessId, branchId, profileId, auditId);
      }),
      db.prepare(`UPDATE businesses SET menu_cache_version=menu_cache_version+1,updated_at=CURRENT_TIMESTAMP
        WHERE id=?1 AND ?2 IS NOT NULL AND ${guarded}`).bind(businessId, branchId, profileId, auditId),
      db.prepare(`SELECT ${guarded} AS applied`).bind(businessId, branchId, profileId, auditId),
    ]);
    return results.at(-1)?.results[0]?.applied ? success({ tables: counts }) : stale();
  } catch (error) {
    if (String(error).includes("FOREIGN KEY constraint failed"))
      return fail(409, "Other records still reference this selection. The reset was rolled back.");
    throw error;
  }
}
