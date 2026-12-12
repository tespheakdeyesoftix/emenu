import { spaMassageBusinessType } from "../../../shared/businessTypes";
import { boolean, Command, conflict, PosError, recordId, sql, type Guard, type PosContext } from "./posApiCore";
import { posAssignableEmployeeSql } from "./saleCommissionStorage";
import { serviceDurationSql } from "./serviceDuration";

const fields = "employee_id,business_id,branch_id,service_started_at,planned_duration_min,service_completed_at";

export function serviceTimingsJson(lineId: string) {
  return `(SELECT json_group_array(json_object(${fields.split(",").map(field => `'${field}',t.${field}`).join(",")}) ORDER BY t.employee_id)
    FROM sale_service_timing t WHERE t.sale_product_id=${lineId})`;
}

export function guardServiceTiming(guard: Guard, lines: {id: string; timings_json?: string}[]) {
  guard.query += ` AND NOT EXISTS (SELECT 1 FROM json_each(?) expected
    WHERE ${serviceTimingsJson("expected.value->>'id'")} IS NOT expected.value->>'timings_json')`;
  guard.params.push(JSON.stringify(lines.map(({id, timings_json}) => ({id, timings_json: timings_json ?? "[]"}))));
}

function supportsServiceTiming(context: PosContext) {
  const identity = context.identity;
  return identity.business_type === spaMassageBusinessType && identity.business_type_group === "health_beauty";
}

// Run after order lines and commissions have been saved, in the submit command batch.
export function startSubmittedServiceTimings(
  context: PosContext, saleId: string, { fullOrder = false } = {},
): D1PreparedStatement[] {
  if (!supportsServiceTiming(context)) return [];
  const { db, identity, profile, now } = context;
  return [sql(db, `INSERT INTO sale_service_timing
    (sale_product_id,employee_id,business_id,branch_id,service_started_at,planned_duration_min)
    SELECT l.id,c.employee_id,s.business_id,s.branch_id,?,${serviceDurationSql()} AS planned_duration_min
    FROM sales s JOIN sale_products l ON l.sale_id=s.id
    JOIN sale_product_commission c ON c.sale_product_id=l.id
      AND c.business_id=s.business_id AND c.branch_id=s.branch_id
    JOIN employee e ON e.business_id=c.business_id AND e.id=c.employee_id
    JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id AND eb.branch_id=s.branch_id
    WHERE s.id=? AND s.business_id=? AND s.branch_id=? AND s.profile_id=?
      AND s.status IN ('submitted','bill_requested')
      AND ${fullOrder ? "l.status IN ('new','submitted')" : "l.status='submitted'"} AND ${posAssignableEmployeeSql}
    GROUP BY l.id,c.employee_id HAVING planned_duration_min > 0
    ON CONFLICT(sale_product_id,employee_id) DO NOTHING`,
    now, saleId, identity.business_id, profile.branch_id, profile.id)];
}

export async function changeSaleServiceTiming(
  context: PosContext, request: Request, employeeId: string, action: "start" | "finish", readOnly: boolean,
) {
  if (!supportsServiceTiming(context))
    throw new PosError(403, "FORBIDDEN", "Therapists are available for Spa & Massage businesses.");
  if (readOnly) throw new PosError(402, "READ_ONLY", "The profile is read only.");
  const command = await Command.read(request, context);
  if (command instanceof Response) return command;
  return writeSaleServiceTiming(context, command, employeeId, action,
    recordId(command.body.sale_id, "sale"), { id: recordId(command.body.line_id, "sale line") });
}

export function importSaleServiceTiming(context: PosContext, command: Command, saleId: string) {
  if (!supportsServiceTiming(context))
    throw new PosError(403, "FORBIDDEN", "Therapists are available for Spa & Massage businesses.");
  const action = boolean(command.body.start, "start") ? "start" : "finish";
  return writeSaleServiceTiming(context, command, recordId(command.body.employee_id, "employee"),
    action, saleId, { key: recordId(command.body.line_key, "sale line key") });
}

async function writeSaleServiceTiming(
  context: PosContext, command: Command, employeeId: string, action: "start" | "finish",
  saleId: string, line: { id: string } | { key: string },
) {
  const {db, identity, profile, now} = context;
  const assignment = `FROM sale_product_commission c
    JOIN sale_products l ON l.id=c.sale_product_id
    JOIN sales s ON s.id=l.sale_id AND s.business_id=c.business_id AND s.branch_id=c.branch_id
    JOIN employee e ON e.id=c.employee_id AND e.business_id=c.business_id
    JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id AND eb.branch_id=c.branch_id
    LEFT JOIN sale_service_timing t ON t.sale_product_id=l.id AND t.employee_id=e.id
    WHERE s.business_id=? AND s.branch_id=? AND s.profile_id=? AND s.id=? AND l.${"id" in line ? "id" : "line_key"}=? AND e.id=?
      AND s.status IN ('open','submitted','bill_requested') AND l.status NOT IN ('void','cancelled','paid')
      AND ${posAssignableEmployeeSql}
    GROUP BY l.id,e.id`;
  const scope = [identity.business_id, profile.branch_id, profile.id, saleId, "id" in line ? line.id : line.key, employeeId];
  const current = await sql(db, `SELECT l.id AS line_id,${serviceDurationSql()} AS duration_min,
    t.service_started_at,t.service_completed_at ${assignment}`, ...scope).first<{
      line_id: string; duration_min: number | null; service_started_at: string | null; service_completed_at: string | null;
    }>();
  if (!current) conflict("This service assignment is no longer available", "SERVICE_ASSIGNMENT_CHANGED");
  if (action === "start" && current.duration_min === null && !current.service_started_at)
    conflict("Set a duration before starting this service", "SERVICE_DURATION_REQUIRED");
  if (action === "finish" && !current.service_started_at)
    conflict("Start the service before finishing it", "SERVICE_NOT_STARTED");
  const lineId = current.line_id;

  const eligible = `SELECT l.id AS line_id,${serviceDurationSql()} AS duration_min,t.service_started_at,t.service_completed_at ${assignment}`;
  const guard: Guard = {
    allowStoreAuthority: true,
    query: `EXISTS (SELECT 1 FROM (${eligible}) timing WHERE timing.line_id=? AND (${action === "start"
      ? "timing.service_started_at IS NOT NULL OR timing.duration_min IS NOT NULL"
      : "timing.service_started_at IS NOT NULL"}))`,
    params: [...scope, lineId],
  };
  const writes = action === "start" ? [sql(db, `INSERT INTO sale_service_timing
    (sale_product_id,employee_id,business_id,branch_id,service_started_at,planned_duration_min)
    SELECT ?,?,?,?,?,duration_min FROM (${eligible}) WHERE duration_min IS NOT NULL
    ON CONFLICT(sale_product_id,employee_id) DO NOTHING`, lineId, employeeId, identity.business_id, profile.branch_id, now, ...scope)]
    : [sql(db, `UPDATE sale_service_timing SET service_completed_at=MAX(service_started_at,?)
      WHERE sale_product_id=? AND employee_id=? AND service_completed_at IS NULL`, now, lineId, employeeId)];
  try {
    return await command.commit(200, guard, writes, {
      query: `SELECT json_object('id', ?, 'service_started_at', service_started_at, 'planned_duration_min', planned_duration_min,
        'service_completed_at', service_completed_at) AS value FROM sale_service_timing WHERE sale_product_id=? AND employee_id=?`,
      params: [saleId, lineId, employeeId],
    });
  } catch (error) {
    const replay = await command.replay();
    if (replay) return replay;
    if (String(error).includes("POS_STATE_CONFLICT"))
      conflict("This service assignment changed. Refresh and try again", "SERVICE_ASSIGNMENT_CHANGED");
    throw error;
  }
}
