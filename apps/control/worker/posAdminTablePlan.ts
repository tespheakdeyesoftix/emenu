import type {
  AdminTablePlan,
  TablePlanAmount,
  TablePlanBill,
  TablePlanTable,
} from "../../../shared/adminTablePlan";
import type { Env } from "./index";
import { invalid, missing, recordId, respond, sql } from "./posApiCore";

function today(timezone: string) {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone: timezone,
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
  }).formatToParts(new Date());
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
export async function readAdminTablePlan(
  db: D1Database,
  url: URL,
  businessId: string,
) {
  const business = await sql(
    db,
    "SELECT timezone FROM businesses WHERE id=?",
    businessId,
  ).first<{ timezone: string }>();
  if (!business) missing("Business");
  const timezone = business.timezone || "Asia/Phnom_Penh",
    date = today(timezone),
    now = new Date().toISOString();
  const branch = url.searchParams.get("branch_id") || "",
    group = url.searchParams.get("group_id") || "";
  if (branch) {
    recordId(branch, "branch_id");
    if (
      !(await sql(
        db,
        "SELECT id FROM branches WHERE business_id=? AND id=? AND is_active=1",
        businessId,
        branch,
      ).first())
    )
      missing("Branch");
  }
  if (group) {
    recordId(group, "group_id");
    if (
      !(await sql(
        db,
        "SELECT id FROM table_groups WHERE business_id=? AND id=? AND is_active=1 AND (?='' OR branch_id=?)",
        businessId,
        group,
        branch,
        branch,
      ).first())
    )
      missing("Table group");
  }
  const tableScope =
    "t.business_id=? AND t.is_active=1 AND g.is_active=1 AND b.is_active=1 AND (?='' OR t.branch_id=?) AND (?='' OR t.group_id=?)";
  const values = [businessId, branch, branch, group, group];
  const joins =
    "FROM restaurant_tables t JOIN table_groups g ON g.business_id=t.business_id AND g.branch_id=t.branch_id AND g.id=t.group_id JOIN branches b ON b.business_id=t.business_id AND b.id=t.branch_id";
  const [branches, groups, tables, bills, completed] = await db.batch([
    sql(
      db,
      "SELECT id,name FROM branches WHERE business_id=? AND is_active=1 ORDER BY name,id",
      businessId,
    ),
    sql(
      db,
      `SELECT g.id,g.branch_id,g.name,b.name AS branch_name,g.table_layout_config
      FROM table_groups g JOIN branches b ON b.business_id=g.business_id AND b.id=g.branch_id
      WHERE g.business_id=? AND g.is_active=1 AND b.is_active=1 AND (?='' OR g.branch_id=?) ORDER BY b.name,g.sort_order,g.name,g.id`,
      businessId,
      branch,
      branch,
    ),
    sql(
      db,
      `SELECT t.id,t.group_id,t.branch_id,t.code,t.label,
      bk.arrival_at AS booking_arrival_at,bk.pax AS booking_pax ${joins}
      LEFT JOIN bookings bk ON bk.id=(SELECT r.id FROM bookings r WHERE r.business_id=t.business_id AND r.branch_id=t.branch_id AND r.table_id=t.id AND r.status='confirmed'
        AND julianday(r.arrival_at)>julianday(?,'-2 hours') AND julianday(r.arrival_at)<=julianday(?,'+30 minutes') ORDER BY julianday(r.arrival_at),r.id LIMIT 1)
      WHERE ${tableScope} ORDER BY b.name,g.sort_order,g.name,t.sort_order,t.code,t.id`,
      now,
      now,
      ...values,
    ),
    sql(
      db,
      `SELECT s.id,s.table_id,s.document_number,s.status,s.customer_name,p.name AS profile_name,s.currency,s.total_minor,s.tip_minor,s.guest_cover,s.created_at,
      COALESCE((SELECT SUM(l.quantity) FROM sale_products l WHERE l.sale_id=s.id AND l.status NOT IN ('void','cancelled')),0) AS item_quantity
      ${joins} JOIN sales s ON s.business_id=t.business_id AND s.branch_id=t.branch_id AND s.table_id=t.id
      JOIN pos_profiles p ON p.business_id=s.business_id AND p.id=s.profile_id
      WHERE ${tableScope} AND s.status IN ('open','submitted','bill_requested') ORDER BY julianday(s.created_at),s.id`,
      ...values,
    ),
    sql(
      db,
      `SELECT t.id AS table_id,s.currency,SUM(s.total_minor) AS amount_minor,
      SUM(CASE WHEN s.reverses_sale_id IS NULL THEN 1 ELSE 0 END) AS served_count
      ${joins} JOIN sales s ON s.business_id=t.business_id AND s.branch_id=t.branch_id AND s.table_id=t.id
      WHERE ${tableScope} AND s.status='paid' AND s.business_date=? GROUP BY t.id,s.currency`,
      ...values,
      date,
    ),
  ]);
  const pending = bills.results as unknown as TablePlanBill[];
  const closed = completed.results as unknown as {
    table_id: string;
    currency: "USD" | "KHR";
    amount_minor: number;
    served_count: number;
  }[];
  const planTables: TablePlanTable[] = (
    tables.results as unknown as Omit<
      TablePlanTable,
      "sales" | "served_count" | "status"
    >[]
  ).map((table) => {
    const sales = pending.filter((bill) => bill.table_id === table.id);
    return {
      ...table,
      sales,
      served_count: closed
        .filter((row) => row.table_id === table.id)
        .reduce((sum, row) => sum + row.served_count, 0),
      status: sales.length
        ? sales.some((bill) => bill.status === "bill_requested")
          ? "bill_requested"
          : "occupied"
        : table.booking_arrival_at
          ? "booked"
          : "available",
    };
  });
  const report: AdminTablePlan = {
    date,
    timezone,
    updated_at: now,
    branches: branches.results as { id: string; name: string }[],
    groups: (
      groups.results as {
        id: string;
        name: string;
        branch_id: string;
        branch_name: string;
        table_layout_config: string | null;
      }[]
    ).map(({ table_layout_config, ...row }) => ({
      ...row,
      layout: table_layout_config
        ? JSON.parse(String(table_layout_config))
        : null,
    })) as AdminTablePlan["groups"],
    tables: planTables,
    summary: {
      tables: planTables.length,
      occupied: planTables.filter((table) => table.sales.length).length,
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
          amount_minor: bill.total_minor + bill.tip_minor,
        })),
      ),
      net_sales: amounts(closed),
    },
  };
  const response = respond(report);
  response.headers.set("cache-control", "private, no-store");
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
