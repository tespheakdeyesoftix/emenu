import { readEmployeePhoto } from "./employeePhoto";
import { spaMassageBusinessType } from "../../../shared/businessTypes";
import {
  choice,
  conflict,
  integer,
  invalid,
  list,
  missing,
  object,
  optionalText,
  recordId,
  sql,
  type Guard,
  type PosContext,
} from "./posApiCore";

const rateTypes = ["standard_rate", "ot_rate"] as const;
export type Commission = {
  employee_id: string;
  rate_type: (typeof rateTypes)[number];
  rate: number;
  duration_min: number | null;
  note: string | null;
};

export const posAssignableEmployeeSql = "e.status='active' AND e.allow_pos_assignment=1";

const presentAtBranch = `EXISTS (
  SELECT 1 FROM attendance a JOIN attendance_shift sh ON sh.business_id=a.business_id AND sh.attendance_id=a.id
  WHERE a.business_id=e.business_id AND a.employee_id=e.id AND a.branch_id=eb.branch_id
    AND a.work_date=?3 AND a.day_off=0 AND sh.is_recorded=1 AND sh.status='present'
)`;

const attendanceRecordedToday = `EXISTS (
  SELECT 1 FROM attendance a
  WHERE a.business_id=e.business_id AND a.employee_id=e.id AND a.work_date=?3
    AND (a.day_off=1 OR EXISTS (
      SELECT 1 FROM attendance_shift sh
      WHERE sh.business_id=a.business_id AND sh.attendance_id=a.id AND sh.is_recorded=1
    ))
)`;

const assignmentRoster = `FROM employee e
  JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id
  WHERE e.business_id=?1 AND eb.branch_id=?2 AND ${posAssignableEmployeeSql}
    AND (${presentAtBranch} OR NOT ${attendanceRecordedToday})`;

export const posTherapistGenderSql = "CASE LOWER(TRIM(e.gender)) WHEN 'male' THEN 'male' WHEN 'female' THEN 'female' END";

export async function registerAssignableEmployees(
  context: PosContext,
  { editing, workDate = context.localDate }: {
    editing?: { saleId: string; lineKey: string };
    workDate?: string;
  } = {},
) {
  const { db, identity, profile } = context;
  const employees = await sql(db, `SELECT e.id,e.employee_name AS name,e.employee_code AS code,
      (e.photo_id IS NOT NULL) AS has_photo,e.allow_pos_assignment,${posTherapistGenderSql} AS gender,
      CASE WHEN ${presentAtBranch} THEN 'present' ELSE 'unrecorded' END AS attendance_status
    ${assignmentRoster}
    AND NOT EXISTS (
      SELECT 1 FROM sale_product_commission commission
      JOIN sale_products line ON line.id=commission.sale_product_id
      JOIN sales sale ON sale.id=line.sale_id
      WHERE commission.business_id=e.business_id AND commission.employee_id=e.id AND commission.branch_id=eb.branch_id
        AND sale.status IN ('open','submitted','bill_requested') AND line.status<>'void'
        AND NOT (sale.profile_id IS ?4 AND sale.id IS ?5 AND line.line_key IS ?6)
    )
    ORDER BY e.employee_name COLLATE NOCASE,e.employee_code,e.id`,
    identity.business_id, profile.branch_id, workDate,
    profile.id, editing?.saleId ?? null, editing?.lineKey ?? null,
  ).all<{
    id: string; name: string; code: string; gender: string | null; has_photo: number;
    allow_pos_assignment: number; attendance_status: string;
  }>();
  return employees.results.map(row => ({ ...row, has_photo: row.has_photo === 1 }));
}

export async function registerEmployeeAssignment(
  context: PosContext,
  editing?: { saleId: string; lineKey: string },
) {
  const { db, identity, profile, localDate } = context;
  const [branch, employees, offlineEmployees] = await Promise.all([
    sql(db, "SELECT spa_commission_settings_json AS settings FROM branches WHERE business_id=? AND id=?",
      identity.business_id, profile.branch_id).first<{ settings: string }>(),
    registerAssignableEmployees(context, { editing }),
    identity.business_type === spaMassageBusinessType && identity.business_type_group === "health_beauty"
      ? sql(db, `SELECT e.id,e.employee_name AS name,e.employee_code AS code,e.allow_pos_assignment,
          (e.photo_id IS NOT NULL) AS has_photo,${posTherapistGenderSql} AS gender,
          CASE WHEN ${presentAtBranch} THEN 'present'
            WHEN ${attendanceRecordedToday} THEN 'unavailable' ELSE 'unrecorded' END AS attendance_status
        FROM employee e JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id
        WHERE e.business_id=?1 AND eb.branch_id=?2 AND ${posAssignableEmployeeSql}
        ORDER BY e.employee_name COLLATE NOCASE,e.id`, identity.business_id, profile.branch_id, localDate)
        .all<{ has_photo: number }>()
      : null,
  ]);
  if (!branch) missing("Branch");
  const settings = JSON.parse(branch.settings);
  return {
    branch_id: profile.branch_id,
    work_date: localDate,
    currency: settings.currency ?? identity.currency,
    standard_rates: settings.standard_rates,
    overtime_rates: settings.overtime_rates,
    employees: employees.map(({ gender: _gender, ...employee }) => employee),
    ...(offlineEmployees && { offline_employees: offlineEmployees.results.map(row => ({
      ...row, has_photo: row.has_photo === 1,
    })) }),
  };
}

export async function registerAssignmentEmployeePhoto(
  context: PosContext,
  bucket: R2Bucket,
  employeeId: string,
) {
  const employee = await sql(context.db,
    `SELECT e.photo_id AS photoId ${assignmentRoster} AND e.id=?4`,
    context.identity.business_id, context.profile.branch_id, context.localDate, employeeId,
  ).first<{ photoId: string | null }>();
  if (!employee) missing("Employee");
  return readEmployeePhoto(bucket, context.identity.business_id, employeeId, employee.photoId);
}

export function saleProductCommissionsJson(line: string, includeName = false) {
  return `(SELECT json_group_array(json_patch(json_object(
    'employee_id',c.employee_id,'rate_type',c.rate_type,'rate',c.rate_minor,'note',c.note${includeName
      ? ",'employee_name',(SELECT employee_name FROM employee WHERE business_id=c.business_id AND id=c.employee_id)"
      : ""}
  ),json_object('duration_min',c.duration_min)) ORDER BY c.employee_id,c.rate_type)
  FROM sale_product_commission c
  WHERE c.sale_product_id=${line})`;
}

export function readCommissions(value: unknown): Commission[] {
  const rows: Commission[] = list(value, "commissions", 100).map(
    (raw) => {
      const entry = object(raw);
      return {
        employee_id: recordId(entry.employee_id, "commission employee"),
        rate_type: choice(entry.rate_type, "commission rate type", rateTypes),
        rate: integer(entry.rate, "commission rate", 0),
        duration_min: entry.duration_min == null ? null
          : integer(entry.duration_min, "commission duration", 1, Number.MAX_SAFE_INTEGER),
        note: optionalText(entry.note, "commission note", 500),
      };
    },
  );
  if (
    new Set(rows.map((row) => `${row.employee_id}:${row.rate_type}`)).size !==
    rows.length
  )
    invalid(
      "Use each commission rate type once per employee on the sale product.",
    );
  return rows;
}

// Older registers omit duration when they send an existing line again.
export function preserveCommissionDurations(rows: Commission[], previous: Commission[]) {
  return rows.map(row => {
    if (row.duration_min != null) return row;
    const saved = previous.find(entry => entry.employee_id === row.employee_id &&
      entry.rate_type === row.rate_type && entry.rate === row.rate);
    return saved?.duration_min == null ? row : { ...row, duration_min: saved.duration_min };
  });
}

type PendingCommissionLine = {
  key: string;
  productId: string;
  sourceId?: string;
  replacedProduct?: boolean;
  commissions?: unknown;
};

export function saleCommissionFields(line: string) {
  return {
    require_select_employee: `(SELECT require_select_employee FROM products WHERE id=${line}.product_id)`,
    commissions: `json(${saleProductCommissionsJson(line + ".id", true)})`,
  };
}

export async function planSaleCommissions(
  context: PosContext,
  guard: Guard,
  saleId: string,
  lines: PendingCommissionLine[],
  checkout: boolean,
) {
  if (!lines.length || (!checkout && lines.every(line => line.commissions === undefined && !line.replacedProduct))) return [];
  const { db, identity, profile } = context;
  const sourceIds = lines.flatMap(line => line.sourceId ? [line.sourceId] : []);
  const stored = sourceIds.length ? (await sql(db,
    `SELECT c.sale_product_id,c.employee_id,c.rate_type,c.rate_minor AS rate,
      c.duration_min,c.note FROM sale_product_commission c
      WHERE c.business_id=? AND c.branch_id=? AND c.sale_product_id IN (SELECT value FROM json_each(?))
      ORDER BY c.employee_id,c.rate_type`,
    identity.business_id, profile.branch_id, JSON.stringify(sourceIds),
  ).all<Commission & { sale_product_id: string }>()).results : [];
  const originals = new Map<string, Commission[]>();
  for (const { sale_product_id, ...row } of stored) {
    const rows = originals.get(sale_product_id) ?? [];
    rows.push(row);
    originals.set(sale_product_id, rows);
  }
  const changes = [];
  const unassigned = [];
  for (const line of lines) {
    const original = originals.get(line.sourceId ?? "") ?? [];
    const rows = line.commissions === undefined ? original
      : preserveCommissionDurations(readCommissions(line.commissions), original);
    if (!rows.length) unassigned.push(line.productId);
    const same = (a: Commission, b: Commission) => a.employee_id === b.employee_id &&
      a.rate_type === b.rate_type && a.rate === b.rate && a.duration_min === b.duration_min && a.note === b.note;
    const added = rows.filter(row => !original.some(previous => same(row, previous)));
    if (line.replacedProduct || added.length || rows.length !== original.length) changes.push({ key: line.key, rows, added });
  }
  if (checkout && unassigned.length) {
    const requirement = "business_id=? AND require_select_employee=1 AND id IN (SELECT value FROM json_each(?))";
    const params = [identity.business_id, JSON.stringify(unassigned)];
    if (await sql(db, `SELECT 1 FROM products WHERE ${requirement} LIMIT 1`, ...params).first())
      conflict("Assign an employee to each required service before closing the bill.", "EMPLOYEE_ASSIGNMENT_REQUIRED");
    guard.query += ` AND NOT EXISTS (SELECT 1 FROM products WHERE ${requirement})`;
    guard.params.push(...params);
  }
  if (!changes.length) return [];
  const employeeIds = [...new Set(changes.flatMap(change => change.added.map(row => row.employee_id)))];
  if (employeeIds.length) {
    const eligible = `NOT EXISTS (SELECT 1 FROM json_each(?) selected WHERE NOT EXISTS (
      SELECT 1 FROM employee e JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id
      WHERE e.business_id=? AND eb.branch_id=? AND e.id=selected.value AND ${posAssignableEmployeeSql}
    ))`;
    const params = [JSON.stringify(employeeIds), identity.business_id, profile.branch_id];
    if (!await sql(db, `SELECT 1 WHERE ${eligible}`, ...params).first())
      invalid("Choose active employees enabled for POS assignment at the sale's branch.");
    guard.query += " AND " + eligible;
    guard.params.push(...params);
  }
  const encoded = JSON.stringify(changes.map(({ key, rows }) => ({ key, rows })));
  return [
    sql(db, `DELETE FROM sale_product_commission WHERE business_id=? AND branch_id=? AND sale_product_id IN (
      SELECT l.id FROM sale_products l JOIN json_each(?) changed ON l.line_key=changed.value->>'key'
      WHERE l.sale_id=? AND l.status<>'void'
    )`, identity.business_id, profile.branch_id, encoded, saleId),
    sql(db, `INSERT INTO sale_product_commission(business_id,branch_id,sale_product_id,employee_id,rate_type,rate_minor,duration_min,note)
      SELECT ?,?,l.id,row.value->>'employee_id',row.value->>'rate_type',
        row.value->>'rate',row.value->>'duration_min',row.value->>'note'
      FROM sale_products l
      JOIN json_each(?) changed ON l.line_key=changed.value->>'key'
      JOIN json_each(changed.value->'rows') row WHERE l.sale_id=? AND l.status<>'void'`,
      identity.business_id, profile.branch_id, encoded, saleId),
  ];
}

export async function savedSaleCommissions(
  context: PosContext,
  guard: Guard,
  saleId: string,
  input: unknown,
  checkout: boolean,
) {
  if (!checkout && input === undefined) return [];
  const changes = new Map<string, unknown>();
  for (const raw of list(input ?? [], "commission lines", 60)) {
    const line = object(raw);
    if (line.commissions === undefined) continue;
    const key = recordId(line.line_key, "line key");
    if (changes.has(key)) invalid("Duplicate commission line");
    changes.set(key, line.commissions);
  }
  if (!checkout && !changes.size) return [];
  const { results } = await sql(context.db, `SELECT id,line_key,product_id FROM sale_products
    WHERE sale_id=? AND status<>'void'`, saleId)
    .all<{ id: string; line_key: string; product_id: string }>();
  const lines = results.map(row => {
    const commissions = changes.get(row.line_key);
    changes.delete(row.line_key);
    return { key: row.line_key, productId: row.product_id, sourceId: row.id, commissions };
  });
  if (changes.size) conflict("The sale item changed. Reload the bill.", "BILL_CHANGED");
  return planSaleCommissions(context, guard, saleId, lines, checkout);
}

