import type {
  AdminTablePlan,
  TablePlanAmount,
  TablePlanBill,
  TablePlanTable,
} from "../../../shared/adminTablePlan";
import type { Env } from "./index";
import { invalid, missing, recordId, respond, sql } from "./posApiCore";
import { cachedReportData } from "./saleReportCache";
import { sellingListRevision } from "./sellingListCache";
import { bookingResultRevision } from "./bookingResultCache";
import { salePaidMinorSql } from "./adminSalePayments";

function today(timezone: string, now: Date) {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: timezone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(now);
  return ["year", "month", "day"]
    .map((key) => parts.find((part) => part.type === key)!.value)
    .join("-");
}
function amounts(
  rows: { currency: "USD" | "KHR"; amount_minor: number }[],
): TablePlanAmount[] {
  const totals = new Map<"USD" | "KHR", number>();
  for (const row of rows) {
    const next = (totals.get(row.currency) || 0) + row.amount_minor;
    if (!Number.isSafeInteger(next))
      invalid(
        "Table plan totals exceed the safe monetary limit. Choose a branch or group.",
      );
    totals.set(row.currency, next);
  }
  return [...totals]
    .sort(([a], [b]) => a.localeCompare(b))
    .map(([currency, amount_minor]) => ({ currency, amount_minor }));
}
type FloorBranch = { id: string; name: string; table_options_token: string | null };
type FloorTable = Pick<TablePlanTable, "id" | "group_id" | "branch_id" | "code" | "label">;
type ServedTable = TablePlanAmount & { table_id: string; branch_id: string; served_count: number };
type Hold = { table_id: string; branch_id: string; status: string; arrival_at: string; pax: number;
  arrival_ms: number; release_ms: number | null; checked_in_with_estimate: number };

type GroupRow = Omit<AdminTablePlan["groups"][number], "layout"> & { table_layout_config: string | null };
type OpenBill = TablePlanBill & { branch_id: string };

function floorQueries(db: D1Database, business: string, branch: string, date: string, utcDay: string) {
  const values = branch ? [business, branch] : [business];
  const from = "FROM table_groups g JOIN branches b ON b.business_id=g.business_id AND b.id=g.branch_id";
  const where = "WHERE g.business_id=? AND b.is_active=1 AND g.is_active=1" + (branch ? " AND g.branch_id=?" : "");
  const scope = branch ? " AND s.branch_id=?" : "";
  return {
    groups: sql(db, `SELECT g.id,g.name,g.branch_id,b.name AS branch_name,g.table_layout_config ${from}
        ${where} ORDER BY b.name,g.sort_order,g.name,g.id`, ...values),
    tables: sql(db, `SELECT t.id,t.group_id,t.branch_id,t.code,t.label ${from}
        JOIN restaurant_tables t ON t.business_id=g.business_id AND t.branch_id=g.branch_id AND t.group_id=g.id
        ${where} AND t.is_active=1 ORDER BY b.name,g.sort_order,g.name,t.sort_order,t.code,t.id`, ...values),
    open: sql(db, `SELECT s.id,s.table_id,s.branch_id,s.document_number,s.status,s.customer_name,COALESCE(p.name,'') AS profile_name,
        s.currency,s.total_minor,s.tip_minor,s.guest_cover,s.created_at,
        MAX(0,s.total_minor+s.tip_minor+s.currency_rounding_minor-${salePaidMinorSql()}) AS balance_minor,
        COALESCE((SELECT SUM(l.quantity) FROM sale_products l WHERE l.sale_id=s.id AND l.status NOT IN ('void','cancelled')),0) AS item_quantity
        FROM sales s INDEXED BY idx_pos_open_bill_branch LEFT JOIN pos_profiles p ON p.business_id=s.business_id AND p.id=s.profile_id
        WHERE s.business_id=?${scope} AND s.table_id IS NOT NULL AND s.status IN ('open','submitted','bill_requested')
        ORDER BY julianday(s.created_at),s.id`, ...values),
    paid: sql(db, `SELECT s.table_id,s.branch_id,s.currency,SUM(s.total_minor) AS amount_minor,
        SUM(CASE WHEN s.reverses_sale_id IS NULL THEN 1 ELSE 0 END) AS served_count FROM sales s
        WHERE s.business_id=?${scope} AND s.table_id IS NOT NULL AND s.status='paid' AND s.business_date=?
        GROUP BY s.branch_id,s.table_id,s.currency`, ...values, date),
    // Today's candidate holds can become visible or expire without a database write.
    holds: sql(db, `SELECT a.table_id,b.branch_id,b.status,b.arrival_at,b.pax,
      round(unixepoch(b.arrival_at,'subsec')*1000) AS arrival_ms,
      round(unixepoch(b.release_at,'subsec')*1000) AS release_ms,
      (b.status='checked_in' AND b.estimate_at IS NOT NULL) AS checked_in_with_estimate
      FROM bookings b JOIN booking_tables a ON a.booking_id=b.id
      WHERE b.business_id=?${branch ? " AND b.branch_id=?" : ""} AND b.status IN ('requested','confirmed','checked_in')
        AND julianday(b.arrival_at)<julianday(?,'+1 day','+30 minutes')
        AND (b.status='checked_in' AND b.estimate_at IS NOT NULL OR COALESCE(julianday(b.release_at),1e9)>julianday(?))
      ORDER BY (b.status='checked_in') DESC,julianday(b.arrival_at),b.id`, ...values, utcDay, utcDay),
  };
}

function floorDirectory(groups: GroupRow[], tables: FloorTable[]) {
  return { tables, groups: groups.map(({ table_layout_config, ...row }) =>
    ({ ...row, layout: table_layout_config ? JSON.parse(table_layout_config) as AdminTablePlan["groups"][number]["layout"] : null })) };
}

function activeBranches(db: D1Database, business: string) {
  return sql(db, "SELECT id,name,table_options_token FROM branches WHERE business_id=? AND is_active=1 ORDER BY name,id", business);
}

async function floorVersions(db: D1Database, business: string, branch: string) {
  // Capture all versions together so a checkout cannot appear as both open and paid.
  const [businessRows, directory] = await db.batch([
    sql(db, `SELECT timezone,
      (SELECT token FROM selling_list_revisions WHERE business_id=?1 AND branch_scope=?2 AND kind='plan') AS open,
      (SELECT token FROM selling_list_revisions WHERE business_id=?1 AND branch_scope=?2 AND kind='plan-paid') AS paid,
      (SELECT token FROM booking_schedule_revisions WHERE business_id=?1 AND branch_scope=?2) AS holds
      FROM businesses WHERE id=?1`, business, branch),
    activeBranches(db, business),
  ]);
  const state = businessRows.results[0] as { timezone: string; open: string | null; paid: string | null; holds: string | null } | undefined;
  if (!state) missing("Business");
  const branches = directory.results as FloorBranch[];
  const scoped = branch ? branches.filter(row => row.id === branch) : branches;
  if (branch && !scoped.length) missing("Branch");
  const layout = scoped.every(row => row.table_options_token !== null) ? JSON.stringify(scoped) : null;
  return { ...state, layout, branches: branches.map(({ id, name }) => ({ id, name })) };
}

async function readFloorData(db: D1Database, url: URL, business: string, branch: string, now: Date) {
  let version = await floorVersions(db, business, branch);
  if (!version.open || !version.paid || !version.holds || !version.layout) {
    if (!version.layout) {
      const values = branch ? [business, branch] : [business];
      await sql(db, `UPDATE branches SET table_options_token=lower(hex(randomblob(16)))
        WHERE business_id=? AND is_active=1 AND table_options_token IS NULL${branch ? " AND id=?" : ""}`, ...values).run();
    }
    await Promise.all([
      version.open || sellingListRevision(db, business, branch, "plan"),
      version.paid || sellingListRevision(db, business, branch, "plan-paid"),
      version.holds || bookingResultRevision(db, business, branch),
    ]);
    version = await floorVersions(db, business, branch);
  }
  const timezone = version.timezone || "Asia/Phnom_Penh", date = today(timezone, now), utcDay = now.toISOString().slice(0, 10);
  const queries = floorQueries(db, business, branch, date, utcDay);
  const [layout, bills, served, holds] = await Promise.all([
    cachedReportData(db, url, business, ["selling-floor-v1", branch], async () => {
      const [groups, tables] = await db.batch([queries.groups, queries.tables]);
      return floorDirectory(groups.results as GroupRow[], tables.results as FloorTable[]);
    }, undefined, async () => version.layout),
    cachedReportData(db, url, business, ["selling-open-tables-v1", branch], async () => (await queries.open.all<OpenBill>()).results,
      undefined, async () => version.open),
    cachedReportData(db, url, business, ["selling-served-tables-v1", branch, date], async () => (await queries.paid.all<ServedTable>()).results,
      undefined, async () => version.paid),
    cachedReportData(db, url, business, ["selling-floor-bookings-v1", branch, utcDay], async () => (await queries.holds.all<Hold>()).results,
      undefined, async () => version.holds),
  ]);
  const statuses = [layout.status, bills.status, served.status, holds.status];
  const status = statuses.includes("BYPASS") ? "BYPASS" : statuses.every(s => s === "HIT") ? "HIT" : "MISS";
  if (status !== "HIT") {
    const current = await floorVersions(db, business, branch);
    if (JSON.stringify(current) !== JSON.stringify(version)) {
      // A mutation crossed a cache fill. Serve one atomic D1 snapshot for this request.
      const zone = current.timezone || "Asia/Phnom_Penh", day = today(zone, now);
      const fresh = floorQueries(db, business, branch, day, utcDay);
      const [branches, groups, tables, open, completed, bookings] = await db.batch([
        activeBranches(db, business), fresh.groups, fresh.tables, fresh.open, fresh.paid, fresh.holds,
      ]);
      const choices = (branches.results as FloorBranch[]).map(({ id, name }) => ({ id, name }));
      if (branch && !choices.some(row => row.id === branch)) missing("Branch");
      return { timezone: zone, date: day, branches: choices, floor: floorDirectory(groups.results as GroupRow[], tables.results as FloorTable[]),
        open: open.results as OpenBill[], completed: completed.results as ServedTable[], bookings: bookings.results as Hold[], status: "BYPASS" };
    }
  }
  return { timezone, date, branches: version.branches, floor: layout.data, open: bills.data, completed: served.data, bookings: holds.data, status };
}

export async function readAdminTablePlan(db: D1Database, url: URL, businessId: string) {
  const branch = url.searchParams.get("branch_id") || "", group = url.searchParams.get("group_id") || "";
  if (branch) recordId(branch, "branch_id");
  if (group) recordId(group, "group_id");
  const now = new Date();
  const { timezone, date, branches, floor, open, completed, bookings, status } = await readFloorData(db, url, businessId, branch, now);
  if (group && !floor.groups.some(row => row.id === group)) {
    const found = await sql(db, `SELECT id FROM table_groups WHERE business_id=? AND id=? AND is_active=1
      AND (?='' OR branch_id=?)`, businessId, group, branch, branch).first();
    if (!found) missing("Table group");
  }
  const visible = floor.tables.filter(row => !group || row.group_id === group);
  const tables = new Map(visible.map(row => [row.id, row.branch_id]));
  const pending: TablePlanBill[] = [], billsByTable = new Map<string, TablePlanBill[]>();
  for (const { branch_id, ...bill } of open) {
    if (tables.get(bill.table_id) !== branch_id) continue;
    pending.push(bill);
    const bills = billsByTable.get(bill.table_id) ?? [];
    bills.push(bill);
    billsByTable.set(bill.table_id, bills);
  }
  const closed = completed.filter(row => tables.get(row.table_id) === row.branch_id);
  const served = new Map<string, number>();
  for (const row of closed) served.set(row.table_id, (served.get(row.table_id) ?? 0) + row.served_count);
  const holds = new Map<string, Hold>();
  for (const hold of bookings) {
    if (tables.get(hold.table_id) === hold.branch_id && !holds.has(hold.table_id) && hold.arrival_ms <= now.getTime() + 30 * 60000 &&
        (hold.checked_in_with_estimate || hold.release_ms === null || hold.release_ms > now.getTime())) holds.set(hold.table_id, hold);
  }
  const planTables: TablePlanTable[] = visible.map(table => {
    const bills = billsByTable.get(table.id) ?? [], hold = holds.get(table.id);
    return { ...table, booking_status: hold?.status ?? null, booking_arrival_at: hold?.arrival_at ?? null,
      booking_pax: hold?.pax ?? null, sales: bills, served_count: served.get(table.id) ?? 0,
      status: bills.some(bill => bill.status === "bill_requested") ? "bill_requested" :
        bills.length || hold?.status === "checked_in" ? "occupied" : hold ? "booked" : "available" };
  });
  const report: AdminTablePlan = {
    date, timezone, updated_at: now.toISOString(), branches, groups: floor.groups, tables: planTables,
    summary: {
      tables: planTables.length,
      occupied: planTables.filter((table) => table.status==="occupied" || table.status==="bill_requested").length,
      available: planTables.filter((table) => table.status === "available")
        .length,
      booked: planTables.filter((table) => table.status === "booked").length,
      bill_requested: planTables.filter(
        (table) => table.status === "bill_requested",
      ).length,
      open_bills: pending.length,
      served_count: closed.reduce((sum, row) => sum + row.served_count, 0),
      outstanding: amounts(
        pending.map((bill) => ({
          currency: bill.currency,
          amount_minor: bill.balance_minor ?? bill.total_minor + bill.tip_minor,
        })),
      ),
      net_sales: amounts(closed),
    },
  };
  const response = respond(report);
  response.headers.set("X-Report-Cache", status);
  return response;
}

/** Floor plans remain private and use the encrypted POS layout storage. */
export async function readAdminTablePlanImage(
  env: Env,
  businessId: string,
  groupId: string,
  imageId: string,
) {
  recordId(groupId, "group_id");
  if (!/^[0-9a-f]{64}$/.test(imageId)) missing("Floor plan");
  const group = await sql(
    env.DB,
    `SELECT g.id FROM table_groups g JOIN branches b ON b.business_id=g.business_id AND b.id=g.branch_id
    WHERE g.business_id=? AND g.id=? AND g.is_active=1 AND b.is_active=1 AND json_extract(g.table_layout_config,'$.canvas.image.id')=?`,
    businessId,
    groupId,
    imageId,
  ).first();
  if (!group) missing("Floor plan");
  const storageKey =
    "private/table-plans/" +
    businessId +
    "/" +
    groupId +
    "/" +
    imageId +
    ".bin";
  const stored = await env.MEDIA.get(storageKey);
  if (!stored) missing("Floor plan");
  const packed = new Uint8Array(await stored.arrayBuffer());
  if (packed.length < 29 || packed.length > 2 * 1024 * 1024 + 28)
    missing("Floor plan");
  const raw = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode("floor-plan-image:v1:" + env.AUTH_PEPPER),
  );
  const key = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, [
    "decrypt",
  ]);
  const image = await crypto.subtle.decrypt(
    {
      name: "AES-GCM",
      iv: packed.slice(0, 12),
      additionalData: new TextEncoder().encode(storageKey),
    },
    key,
    packed.slice(12),
  );
  return new Response(image, {
    headers: {
      "content-type": "image/png",
      "cache-control": "private, no-store",
      "x-content-type-options": "nosniff",
    },
  });
}
