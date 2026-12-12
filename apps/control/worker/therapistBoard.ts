import { spaMassageBusinessType } from "../../../shared/businessTypes";
import { dateValue } from "./attendanceAccess";
import {
  approvedAttendanceLeave,
  approvedFullDayLeave,
  recordedAttendanceAbsent,
  recordedAttendanceDayOff,
  recordedAttendancePresent,
} from "./attendanceStatusSql";
import { missing, PosError, recordId, sql, type PosContext } from "./posApiCore";
import { currentWorkingDay } from "./posApiShifts";
import { storeAuthority } from "./posApiStore";
import { serviceDurationSql as serviceDuration } from "./serviceDuration";
import {
  posAssignableEmployeeSql,
  posTherapistGenderSql,
  registerAssignableEmployees,
} from "./saleCommissionStorage";

type StoreDay = { date: string | null; id: string | null };

async function therapistPeriod(context: PosContext, storeDay: StoreDay) {
  const { identity, localDate } = context;
  if (identity.business_type !== spaMassageBusinessType || identity.business_type_group !== "health_beauty")
    throw new PosError(403, "FORBIDDEN", "Therapists are available for Spa & Massage businesses.");

  // Store registers may open or close a working day before the cloud receives it.
  const workingDay = storeDay.date !== null && await storeAuthority(context)
    ? (storeDay.date === "" ? null : {
      id: recordId(storeDay.id, "working day"),
      business_date: dateValue(storeDay.date),
    })
    : await currentWorkingDay(context);
  return { workDate: workingDay?.business_date ?? localDate, workingDayId: workingDay?.id ?? null };
}

function paidTherapistCommissions(workingDayId: string | null) {
  const period = workingDayId === null ? "s.business_date" : "s.working_day_id";
  return `FROM sale_product_commission c
    JOIN sale_products l ON l.id=c.sale_product_id
    JOIN sales s ON s.id=l.sale_id
    WHERE c.business_id=? AND c.branch_id=? AND ${period}=?
      AND s.status='paid' AND s.reverses_sale_id IS NULL AND l.status NOT IN ('void','cancelled')
      AND NOT EXISTS (SELECT 1 FROM sales reversal
        WHERE reversal.business_id=s.business_id AND reversal.reverses_sale_id=s.id AND reversal.status='paid')`;
}

export async function readTherapistBoard(context: PosContext, storeDay: StoreDay, writable: boolean) {
  const { db, identity, profile } = context;
  const { workDate, workingDayId } = await therapistPeriod(context, storeDay);
  const branch = [identity.business_id, profile.branch_id] as const;
  const [roster, assignments, completed, attendance] = await Promise.all([
    registerAssignableEmployees(context, { workDate }),
    sql(db, `SELECT e.id,e.employee_name AS name,e.employee_code AS code,${posTherapistGenderSql} AS gender,
        (e.photo_id IS NOT NULL) AS has_photo,l.id AS line_id,l.line_key,l.product_name,
        s.id AS sale_id,s.profile_id,s.document_number,s.table_label,s.table_code,
        t.service_started_at,t.planned_duration_min,t.service_completed_at,
        ${serviceDuration()} AS duration_min
      FROM sale_product_commission c
      JOIN employee e ON e.business_id=c.business_id AND e.id=c.employee_id
      JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id AND eb.branch_id=c.branch_id
      JOIN sale_products l ON l.id=c.sale_product_id
      JOIN sales s ON s.id=l.sale_id
      LEFT JOIN sale_service_timing t ON t.sale_product_id=l.id AND t.employee_id=e.id
      WHERE c.business_id=? AND c.branch_id=? AND ${posAssignableEmployeeSql}
        AND s.status IN ('open','submitted','bill_requested') AND l.status NOT IN ('void','cancelled','paid')
      GROUP BY e.id,l.id
      ORDER BY s.created_at DESC,l.line_number,l.id`, ...branch).all<{
      id: string; name: string; code: string; gender: string | null;
      has_photo: number; line_id: string; line_key: string | null;
      product_name: string; sale_id: string; profile_id: string; document_number: string | null;
      service_started_at: string | null; planned_duration_min: number | null; service_completed_at: string | null;
      table_label: string | null; table_code: string | null; duration_min: number | null;
    }>(),
    sql(db, `SELECT employee_id,currency,COUNT(*) AS count,
        COALESCE(SUM(duration_min),0) AS minutes,SUM(earned_minor) AS earned_minor
      FROM (
        SELECT c.employee_id,s.currency,${serviceDuration()} AS duration_min,SUM(c.rate_minor) AS earned_minor
        ${paidTherapistCommissions(workingDayId)}
        GROUP BY c.employee_id,l.id
      )
      GROUP BY employee_id,currency ORDER BY employee_id,currency`, ...branch, workingDayId ?? workDate).all<{
      employee_id: string; currency: string; count: number; minutes: number; earned_minor: number;
    }>(),
    sql(db, `${approvedAttendanceLeave}
      SELECT COUNT(CASE WHEN status='absent' THEN 1 END) AS absent,
        COUNT(status) AS absent_or_day_off
      FROM (
        SELECT CASE
          WHEN a.day_off=1 THEN 'day_off'
          WHEN ${recordedAttendancePresent} OR ${approvedFullDayLeave} THEN NULL
          WHEN ${recordedAttendanceAbsent} THEN 'absent'
          WHEN ${recordedAttendanceDayOff} THEN 'day_off'
        END AS status
        FROM attendance a
        JOIN employee e ON e.business_id=a.business_id AND e.id=a.employee_id
        JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id AND eb.branch_id=a.branch_id
        WHERE a.business_id=?1 AND a.branch_id=?2 AND a.work_date=?3 AND ${posAssignableEmployeeSql}
      )`, ...branch, workDate).first<{ absent: number; absent_or_day_off: number }>(),
  ]);
  type Assignment = {
    sale_id: string; line_id: string; line_key: string | null; product_name: string;
    document_number: string | null; room: string | null; duration_min: number | null;
    can_manage_timing: boolean; service_started_at: string | null;
    planned_duration_min: number | null; service_completed_at: string | null;
  };
  type DailyTotals = {
    completed_today: number; served_minutes_today: number; earned_today: Record<string, number>;
  };
  type Therapist = DailyTotals & {
    id: string; name: string; code: string; gender: string | null;
    has_photo: boolean; attendance_status?: string;
    assignments: Assignment[];
  };
  const totals = new Map<string, DailyTotals>();
  for (const row of completed.results) {
    const daily: DailyTotals = totals.get(row.employee_id) ?? {
      completed_today: 0, served_minutes_today: 0, earned_today: {},
    };
    daily.completed_today += row.count;
    daily.served_minutes_today += row.minutes;
    daily.earned_today[row.currency] = row.earned_minor;
    totals.set(row.employee_id, daily);
  }
  const emptyToday: DailyTotals = {
    completed_today: 0, served_minutes_today: 0, earned_today: { [identity.currency]: 0 },
  };
  const therapists = new Map<string, Therapist>(roster.map(({ id, name, code, gender, has_photo, attendance_status }) =>
    [id, { id, name, code, gender, has_photo, attendance_status, ...(totals.get(id) ?? emptyToday), assignments: [] }]));
  for (const row of assignments.results) {
    const therapist = therapists.get(row.id) ?? {
      id: row.id, name: row.name, code: row.code, gender: row.gender, has_photo: Boolean(row.has_photo),
      ...(totals.get(row.id) ?? emptyToday), assignments: [],
    };
    therapist.assignments.push({
      sale_id: row.sale_id, line_id: row.line_id, line_key: row.line_key, product_name: row.product_name,
      document_number: row.document_number, room: row.table_label || row.table_code, duration_min: row.duration_min,
      can_manage_timing: writable && row.profile_id === profile.id,
      service_started_at: row.service_started_at, planned_duration_min: row.planned_duration_min,
      service_completed_at: row.service_completed_at,
    });
    therapists.set(row.id, therapist);
  }
  return {
    branch_id: profile.branch_id,
    work_date: workDate,
    working_day_id: workingDayId,
    active_working_day: workingDayId !== null,
    absent_today: attendance?.absent ?? 0,
    absent_or_day_off_today: attendance?.absent_or_day_off ?? 0,
    therapists: [...therapists.values()],
  };
}

export async function readTherapistCommissions(
  context: PosContext,
  storeDay: StoreDay,
  employeeId: string,
) {
  const { db, identity, profile } = context;
  const { workDate, workingDayId } = await therapistPeriod(context, storeDay);
  const branch = [identity.business_id, profile.branch_id] as const;
  const employee = await sql(db, `SELECT e.id FROM employee e
    JOIN employee_branches eb ON eb.business_id=e.business_id AND eb.employee_id=e.id
    WHERE e.business_id=? AND eb.branch_id=? AND e.id=? AND ${posAssignableEmployeeSql}`,
    ...branch, employeeId).first();
  if (!employee) missing("Therapist");

  const rows = await sql(db, `SELECT l.id AS line_id,l.product_name,c.duration_min,
      ${serviceDuration(" OVER (PARTITION BY l.id)")} AS service_duration_min,
      c.rate_type,c.rate_minor,s.currency
    ${paidTherapistCommissions(workingDayId)} AND c.employee_id=?
    ORDER BY COALESCE(s.settled_at,s.created_at) DESC,s.id,l.line_number,l.id,c.rate_type`,
    ...branch, workingDayId ?? workDate, employeeId).all();
  return {
    branch_id: profile.branch_id,
    work_date: workDate,
    working_day_id: workingDayId,
    employee_id: employeeId,
    currency: identity.currency,
    commissions: rows.results,
  };
}
