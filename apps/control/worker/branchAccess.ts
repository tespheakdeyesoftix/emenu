import type { Env } from "./index";

export type BranchAccess = { businessId: string; branchIds: string[] };
const scopes = new WeakMap<object, string>();
export const branchScopeKey = (db: D1Database) => scopes.get(db) || "";

export async function readBranchAccess(
  db: D1Database,
  businessId: string,
  userId: string,
): Promise<BranchAccess | null> {
  const member = await db
    .prepare(
      `SELECT role,branch_access_restricted AS restricted FROM memberships
    WHERE business_id=? AND user_id=?`,
    )
    .bind(businessId, userId)
    .first<{ role: string; restricted: number }>();
  if (member && (member.role === "owner" || !member.restricted)) return null;
  const { results } = await db
    .prepare(
      `SELECT g.branch_id AS id FROM user_branch_grants g
    JOIN branches b ON b.business_id=g.business_id AND b.id=g.branch_id
    WHERE g.business_id=? AND g.user_id=? ORDER BY g.branch_id`,
    )
    .bind(businessId, userId)
    .all<{ id: string }>();
  return { businessId, branchIds: results.map((row) => row.id) };
}

// Central read boundary: every referenced branch-bearing table is shadowed by a
// scoped CTE before the original query executes. This also scopes subqueries,
// aggregates, exports, UNIONs, detail lookups and INSERT ... SELECT validation.
// main-qualified backing tables prevent recursive CTE resolution. The inventory
// test fails when a migration adds a branch column without adding it here.
export const branchTables = [
  "table_groups",
  "restaurant_tables",
  "analytics_events",
  "orders",
  "branch_booking_settings",
  "telegram_notifications",
  "branch_webhooks",
  "branch_webhook_events",
  "pos_profiles",
  "working_days",
  "cashier_shifts",
  "pos_store_authorities",
  "pos_store_recoveries",
  "pos_document_ranges",
  "branch_mini_apps",
  "mini_app_launch_codes",
  "mini_app_sessions",
  "sales",
  "sale_product_commission",
  "bookings",
  "user_branch_grants",
  "employee_branches",
  "attendance",
  "employee_shift_assignment",
  "leave_request_branches",
  "payroll_run",
  "payroll_payslip",
  "payroll_payment",
  "employee_salary_advance",
] as const;
// These records inherit the tenant solely through their branch foreign key.
export const branchTablesWithoutBusiness = ["pos_document_ranges"] as const;
export const branchChildTables: Record<string, [string, string]> = {
  order_products: ["order_id", "orders"],
  telegram_order_deliveries: ["order_id", "orders"],
  cash_floats: ["shift_id", "cashier_shifts"],
  cashier_shift_closing_counts: ["shift_id", "cashier_shifts"],
  cashier_shift_reopens: ["shift_id", "cashier_shifts"],
  cashier_overview_ledger_revisions: ["shift_id", "cashier_shifts"],
  sale_products: ["sale_id", "sales"],
  sale_payments: ["sale_id", "sales"],
  pos_sale_reopens: ["sale_id", "sales"],
  sale_invoice_shares: ["sale_id", "sales"],
  customer_repayment_allocations: ["sale_id", "sales"],
  booking_tables: ["booking_id", "bookings"],
  booking_history: ["booking_id", "bookings"],
  booking_shares: ["booking_id", "bookings"],
  telegram_booking_deliveries: ["booking_id", "bookings"],
  attendance_shift: ["attendance_id", "attendance"],
  attendance_log: ["attendance_id", "attendance"],
  payroll_payslip_line: ["payslip_id", "payroll_payslip"],
  payroll_commission_claim: ["payslip_line_id", "payroll_payslip_line"],
  employee_salary_advance_repayment: ["advance_id", "employee_salary_advance"],
};
const literal = (value: string) => "'" + value.replaceAll("'", "''") + "'";

function sqlWords(query: string) {
  const words: { value: string; start: number; end: number; depth: number }[] =
    [];
  let depth = 0,
    i = 0;
  while (i < query.length) {
    if (query.startsWith("--", i)) {
      const end = query.indexOf("\n", i);
      i = end < 0 ? query.length : end + 1;
      continue;
    }
    if (query.startsWith("/*", i)) {
      const end = query.indexOf("*/", i + 2);
      i = end < 0 ? query.length : end + 2;
      continue;
    }
    if (query[i] === "'") {
      i++;
      while (i < query.length) {
        if (query[i++] === "'") {
          if (query[i] === "'") i++;
          else break;
        }
      }
      continue;
    }
    if (query[i] === "(") {
      depth++;
      i++;
      continue;
    }
    if (query[i] === ")") {
      depth--;
      i++;
      continue;
    }
    const start = i,
      char = query[i];
    if (char === '"' || char === "`" || char === "[") {
      const close = char === "[" ? "]" : char;
      i++;
      while (i < query.length) {
        if (query[i++] === close) {
          if (query[i] === close) i++;
          else break;
        }
      }
      words.push({
        value: query.slice(start + 1, i - 1).toLowerCase(),
        start,
        end: i,
        depth,
      });
      continue;
    }
    if (/[a-zA-Z_]/.test(char)) {
      while (i < query.length && /[a-zA-Z0-9_]/.test(query[i])) i++;
      words.push({
        value: query.slice(start, i).toLowerCase(),
        start,
        end: i,
        depth,
      });
      continue;
    }
    i++;
  }
  return words;
}

function restrictMutation(query: string, predicates: Record<string, string>) {
  const words = sqlWords(query).filter((word) => word.depth === 0);
  const mutation = words.findIndex(
    (word) => word.value === "update" || word.value === "delete",
  );
  if (mutation < 0) return query;
  const tail = query.slice(words[mutation].start);
  const match = tail.match(
    /^(?:UPDATE\s+(?:OR\s+(?:ROLLBACK|ABORT|REPLACE|FAIL|IGNORE)\s+)?|DELETE\s+FROM\s+)(?:main\s*\.\s*)?["`\[]?([a-zA-Z_][a-zA-Z0-9_]*)["`\]]?(?:\s+AS\s+([a-zA-Z_][a-zA-Z0-9_]*))?/i,
  );
  if (!match) return query;
  const table = match[1].toLowerCase(),
    predicate = predicates[table];
  if (!predicate) return query;
  const qualifier = match[2] || table;
  const condition = predicate.replace(
    /\b(branch_id|business_id|id|sale_id|shift_id|booking_id|order_id|attendance_id)\b/,
    `${qualifier}.$1`,
  );
  const where = words
    .slice(mutation + 1)
    .find((word) => word.value === "where");
  const ending =
    words
      .slice(mutation + 1)
      .find((word) => ["returning", "order", "limit"].includes(word.value))
      ?.start ?? query.replace(/;?\s*$/, "").length;
  return where
    ? query.slice(0, where.end) +
        ` (${condition}) AND (` +
        query.slice(where.end, ending) +
        ") " +
        query.slice(ending)
    : query.slice(0, ending) + ` WHERE ${condition} ` + query.slice(ending);
}

export function branchScopedSql(query: string, access: BranchAccess) {
  // A main-qualified read must not bypass the scoped table name. Work from SQL
  // tokens so text inside comments, notes and JSON is never rewritten.
  const sourceWords = sqlWords(query);
  for (let i = sourceWords.length - 3; i >= 0; i--) {
    if (
      ["from", "join"].includes(sourceWords[i].value) &&
      sourceWords[i + 1].value === "main" &&
      query.slice(sourceWords[i + 1].end, sourceWords[i + 2].start).trim() ===
        "." &&
      ["branches", "employee", ...branchTables, ...Object.keys(branchChildTables)].includes(
        sourceWords[i + 2].value,
      )
    )
      query =
        query.slice(0, sourceWords[i + 1].start) +
        query.slice(sourceWords[i + 2].start);
  }
  // Ignore identifiers in string literals and comments, and preserve positional
  // bind numbers: scope values come from the authenticated database grant set.
  const identifiers = new Set(
    (
      query
        .replace(/'(?:''|[^'])*'|--[^\n]*|\/\*[\s\S]*?\*\//g, " ")
        .match(/[a-zA-Z_][a-zA-Z0-9_]*/g) || []
    ).map((word) => word.toLowerCase()),
  );
  const ids = "SELECT id FROM __control_branch_ids";
  const business = literal(access.businessId);
  const definitions: string[] = [];
  const predicates: Record<string, string> = {};
  const add = (table: string, where: string) => {
    predicates[table] = where;
    if (identifiers.has(table))
      definitions.push(
        `${table} AS (SELECT ${identifiers.has("rowid") ? "rowid AS rowid," : ""}* FROM main.${table} WHERE ${where})`,
      );
  };
  add("branches", `business_id=${business} AND id IN (${ids})`);
  add("employee", `business_id=${business} AND id IN (SELECT employee_id FROM main.employee_branches WHERE business_id=${business} AND branch_id IN (${ids}))`);
  for (const table of branchTables)
    add(
      table,
      (branchTablesWithoutBusiness as readonly string[]).includes(table)
        ? `branch_id IN (SELECT id FROM main.branches WHERE business_id=${business} AND id IN (${ids}))`
        : `business_id=${business} AND branch_id IN (${ids})`,
    );
  for (const [table, [column, parent]] of Object.entries(branchChildTables))
    add(
      table,
      `${column} IN (SELECT id FROM main.${parent} WHERE ${predicates[parent]})`,
    );
  if (!definitions.length) return query;
  // INDEXED BY names an index on a physical table and cannot target a scoped
  // CTE. Let SQLite push predicates into the backing table and choose its index.
  const hints = sqlWords(query);
  for (let i = hints.length - 3; i >= 0; i--) {
    if (hints[i].value === "indexed" && hints[i + 1].value === "by")
      query = query.slice(0, hints[i].start) + query.slice(hints[i + 2].end);
  }
  query = restrictMutation(query, predicates);
  const prefix =
    `__control_branch_ids AS (SELECT value AS id FROM json_each(${literal(JSON.stringify(access.branchIds))})),` +
    definitions.join(",");
  // DML targets name the real table, so UPDATE/DELETE also receive an explicit
  // branch predicate. Inserts and branch changes retain API reference validation.
  const [first, second] = sqlWords(query);
  if (first?.value === "with") {
    const end = second?.value === "recursive" ? second.end : first.end;
    return query.slice(0, end) + ` ${prefix},` + query.slice(end);
  }
  return `WITH ${prefix} ${query}`;
}

export function branchScopedDatabase(
  db: D1Database,
  access: BranchAccess,
): D1Database {
  const key = JSON.stringify([access.businessId, [...access.branchIds].sort()]);
  const wrap = (database: object): object => {
    const scoped = new Proxy(database, {
      get(target, property) {
        if (property === "prepare")
          return (query: string) =>
            (target as D1Database).prepare(branchScopedSql(query, access));
        if (property === "exec")
          return (query: string) =>
            (target as D1Database).exec(branchScopedSql(query, access));
        if (property === "withSession")
          return (...args: Parameters<D1Database["withSession"]>) =>
            wrap((target as D1Database).withSession(...args));
        const value = Reflect.get(target, property, target);
        return typeof value === "function" ? value.bind(target) : value;
      },
    });
    scopes.set(scoped, key);
    return scoped;
  };
  return wrap(db) as D1Database;
}

export async function branchScopedEnvironment(
  env: Env,
  businessId: string,
  userId: string,
): Promise<Env> {
  const access = await readBranchAccess(env.DB, businessId, userId);
  if (!access) return env;
  const DB = branchScopedDatabase(env.DB, access);
  const hash = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(branchScopeKey(DB)),
  );
  const prefix =
    "branch-access:" +
    Array.from(new Uint8Array(hash), (byte) =>
      byte.toString(16).padStart(2, "0"),
    ).join("") +
    ":";
  // Private directory/catalog caches must never reuse an unrestricted entry.
  const CATALOG_CACHE = new Proxy(env.CATALOG_CACHE, {
    get(target, property) {
      const value = Reflect.get(target, property, target);
      if (
        ["get", "getWithMetadata", "put", "delete"].includes(String(property))
      )
        return (key: string, ...args: unknown[]) =>
          value.call(target, prefix + key, ...args);
      return typeof value === "function" ? value.bind(target) : value;
    },
  });
  return { ...env, DB, CATALOG_CACHE };
}
