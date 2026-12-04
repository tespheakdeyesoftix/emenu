import type { ControlPage } from "../../../shared/controlPages";
import { pendingSaleStatuses } from "../../../shared/pendingSales";
import type {
  WorkspaceActivityGroup,
  WorkspaceActivityItem,
  WorkspaceHome,
  WorkspaceHomeCounts,
} from "../../../shared/workspaceHome";
import { expectedBookingsSql } from "./bookingHost";

const previewLimit = 12;
const pendingStatuses = pendingSaleStatuses.map((status) => `'${status}'`).join(",");
const activitySources = {
  pendingSales: {
    page: "pendingSales",
    scope: `FROM sales s WHERE s.business_id=? AND s.branch_id=? AND s.status IN (${pendingStatuses})`,
    fields: `s.id,coalesce(nullif(s.document_number,''),s.id) AS reference,s.business_date AS date,
      coalesce(nullif(s.table_label,''),s.customer_name,'') AS detail,s.status,s.total_minor AS amountMinor,s.currency`,
    order: "s.created_at,s.id",
  },
  todaysBookings: {
    page: "bookings",
    scope: `FROM bookings b WHERE b.business_id=? AND b.branch_id=? AND b.arrival_date=? AND ${expectedBookingsSql}`,
    fields: `b.id,b.id AS reference,b.arrival_date AS date,b.guest_name AS detail,b.status,
      b.arrival_time AS time,b.pax AS guests`,
    order: "b.arrival_time,b.id",
  },
  ordersToAccept: {
    page: "orders",
    scope: "FROM orders o WHERE o.business_id=? AND o.branch_id=? AND o.status='submitted'",
    fields: `o.id,coalesce(nullif(o.order_number,''),o.id) AS reference,o.posting_date AS date,o.status,
      coalesce((SELECT t.label FROM restaurant_tables t
        WHERE t.id=o.table_id AND t.business_id=o.business_id AND t.branch_id=o.branch_id),'') AS detail,
      round(o.total_amount * CASE WHEN o.currency='USD' THEN 100 ELSE 1 END) AS amountMinor,o.currency`,
    order: "o.posting_date,o.order_number,o.id",
  },
} satisfies Record<WorkspaceActivityGroup, { page: ControlPage; scope: string; fields: string; order: string }>;

export async function readWorkspaceHome(
  db: D1Database,
  businessId: string,
  branchId: string,
  businessDate: string,
  pages: readonly ControlPage[],
  includeActivity = false,
): Promise<WorkspaceHome> {
  const groups = (Object.keys(activitySources) as WorkspaceActivityGroup[])
    .filter((group) => pages.includes(activitySources[group].page));
  const counts: WorkspaceHomeCounts = {};
  const activity: WorkspaceHome["activity"] = includeActivity ? {} : undefined;
  if (groups.length) {
    const queries = groups.flatMap((group) => {
      const { fields, scope, order } = activitySources[group];
      const args = group === "todaysBookings"
        ? [businessId, branchId, businessDate]
        : [businessId, branchId];
      const count = db.prepare(`SELECT count(*) AS total ${scope}`).bind(...args);
      return includeActivity
        ? [count, db.prepare(`SELECT ${fields} ${scope} ORDER BY ${order} LIMIT ?`).bind(...args, previewLimit)]
        : [count];
    });
    const results = await db.batch(queries);
    groups.forEach((group, index) => {
      const offset = index * (includeActivity ? 2 : 1);
      counts[group] = (results[offset].results[0] as { total: number }).total;
      if (activity) activity[group] = results[offset + 1].results as WorkspaceActivityItem[];
    });
  }
  return { branchId, businessDate, counts, activity };
}
