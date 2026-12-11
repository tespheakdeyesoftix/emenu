import { bookingDateAt } from "../../../shared/booking";
import { localInstant } from "../../../shared/bookingTime";
import {
  approvedAttendanceLeave,
  approvedFullDayLeave,
  recordedAttendanceAbsent,
  recordedAttendanceAbsentWith,
  recordedAttendanceDayOff,
  recordedAttendancePresent,
} from "./attendanceStatusSql";
import {
  activeShiftIds,
  scheduledAssignments,
} from "./employeeShiftAssignments";
import {
  attendanceMarks,
  attendanceStatuses,
  punchTypes,
  type AttendanceDay,
  type AttendanceDayPage,
  type AttendanceLogEntry,
  type AttendanceMark,
  type AttendancePunch,
  type AttendanceShift,
  type AttendanceStatus,
  type AttendanceSummary,
  type EmployeeTodayAttendance,
  type PayrollAttendanceCounts,
  type PayrollAttendanceMonth,
} from "../../../shared/employeeAttendance";
import type {
  PayrollPayslip,
  PayrollRun,
} from "../../../shared/employeePayroll";
import {
  attendanceBranches,
  attendancePage,
  attendanceRevision,
  chooseAttendanceBranch,
  commitAttendance,
  dateValue,
  nextDate,
  shiftsIn,
  type AttendanceBranch,
  type AttendanceContext,
} from "./attendanceAccess";
import {
  bodyOf,
  boolean,
  choice,
  conflict,
  invalid,
  list,
  missing,
  newId,
  object,
  optionalText,
  recordId,
  respond,
  sql,
} from "./posApiCore";

type DailyRecord = {
  id: string;
  employeeId: string;
  revision: string;
  dayOff: number;
  note: string | null;
  checkInTime: string | null;
  checkOutTime: string | null;
  isLateCheckIn: number | null;
  isEarlyCheckOut: number | null;
};
type StoredShift = Omit<
  AttendanceShift,
  "punches" | "workedMinutes" | "missingCheckout"
> & {
  attendanceId: string;
  isRecorded: number;
};
type StoredLog = AttendanceLogEntry & { attendanceId: string };
type LeaveCoverage = {
  employeeId: string;
  shiftId: string | null;
  shiftName: string | null;
};

function groupBy<T>(items: T[], key: (item: T) => string) {
  const grouped = new Map<string, T[]>();
  for (const item of items) {
    const id = key(item);
    const group = grouped.get(id);
    if (group) group.push(item);
    else grouped.set(id, [item]);
  }
  return grouped;
}

function activePunches(logs: StoredLog[]): AttendancePunch[] {
  const corrected = new Set(logs.map((log) => log.correctionOfId));
  return logs
    .flatMap(({ id, type, occurredAt }) =>
      type === "void" || !occurredAt || corrected.has(id)
        ? []
        : [{ id, type, occurredAt }],
    )
    .sort((left, right) => left.occurredAt.localeCompare(right.occurredAt));
}

function punchSummary(punches: AttendancePunch[]) {
  let minutes = 0;
  let checkIn: string | undefined;
  let lastTime = "";
  for (const punch of punches) {
    if (
      punch.occurredAt <= lastTime ||
      (punch.type === "check_in") === Boolean(checkIn)
    )
      invalid(
        "Punches must alternate check-in and check-out, with each time later than the previous one.",
      );
    if (punch.type === "check_in") checkIn = punch.occurredAt;
    else {
      minutes += Math.floor(
        (Date.parse(punch.occurredAt) - Date.parse(checkIn!)) / 60000,
      );
      checkIn = undefined;
    }
    lastTime = punch.occurredAt;
  }
  return { workedMinutes: minutes, missingCheckout: Boolean(checkIn) };
}

async function readAttendanceRecords(
  { raw, actor }: AttendanceContext,
  branchId: string,
  workDates: string[],
  employeeIds: string[],
  includeLogs = true,
) {
  const bindings = [
    actor.businessId,
    branchId,
    JSON.stringify(workDates),
    JSON.stringify(employeeIds),
  ];
  const dayFilter =
    "a.business_id=?1 AND a.branch_id=?2 AND a.work_date IN (SELECT value FROM json_each(?3)) AND a.employee_id IN (SELECT value FROM json_each(?4))";
  const [days, shifts, leave, logs] = await raw.batch([
    sql(
      raw,
      `SELECT a.work_date AS workDate,a.id,a.employee_id AS employeeId,a.revision,a.day_off AS dayOff,a.note,
      a.check_in_time AS checkInTime,a.check_out_time AS checkOutTime,a.is_late_check_in AS isLateCheckIn,a.is_early_check_out AS isEarlyCheckOut
      FROM attendance a WHERE ${dayFilter}`,
      ...bindings,
    ),
    sql(
      raw,
      `SELECT s.id,s.shift_id AS shiftId,s.shift_name AS name,s.scheduled_start_at AS scheduledStartAt,
      s.scheduled_end_at AS scheduledEndAt,CASE WHEN s.day_off=1 THEN 'day_off' ELSE s.status END AS status,
      s.note,s.attendance_id AS attendanceId,s.is_recorded AS isRecorded
      FROM attendance_shift s JOIN attendance a ON a.business_id=s.business_id AND a.id=s.attendance_id
      WHERE ${dayFilter} ORDER BY s.scheduled_start_at,s.shift_id`,
      ...bindings,
    ),
    sql(
      raw,
      `SELECT d.value AS workDate,r.employee_id AS employeeId,r.shift_id AS shiftId,r.shift_name AS shiftName FROM leave_request r
      JOIN leave_request_branches b ON b.business_id=r.business_id AND b.leave_request_id=r.id
      JOIN json_each(?3) d ON d.value BETWEEN r.from_date AND r.to_date
      WHERE r.business_id=?1 AND b.branch_id=?2 AND r.status='approved'
      AND r.employee_id IN (SELECT value FROM json_each(?4))`,
      ...bindings,
    ),
    ...(includeLogs
      ? [
          sql(
            raw,
            `SELECT l.id,l.attendance_shift_id AS shiftId,l.event_type AS type,l.occurred_at AS occurredAt,
      l.recorded_by_user_id AS recordedByUserId,l.created_at AS createdAt,l.correction_of_id AS correctionOfId,l.note,l.attendance_id AS attendanceId
      FROM attendance_log l JOIN attendance a ON a.business_id=l.business_id AND a.id=l.attendance_id
      WHERE ${dayFilter} ORDER BY l.created_at,l.rowid`,
            ...bindings,
          ),
        ]
      : []),
  ]);
  const daysByDate = groupBy(
    days.results as (DailyRecord & { workDate: string })[],
    (day) => day.workDate,
  );
  const leaveByDate = groupBy(
    leave.results as (LeaveCoverage & { workDate: string })[],
    (item) => item.workDate,
  );
  const shiftsByAttendance = groupBy(
    shifts.results as StoredShift[],
    (shift) => shift.attendanceId,
  );
  const logsByAttendance = groupBy(
    (logs?.results ?? []) as StoredLog[],
    (log) => log.attendanceId,
  );
  return (workDate: string) => ({
    days: new Map(
      (daysByDate.get(workDate) ?? []).map((day) => [day.employeeId, day]),
    ),
    shifts: shiftsByAttendance,
    logs: logsByAttendance,
    leave: groupBy(leaveByDate.get(workDate) ?? [], (item) => item.employeeId),
  });
}

async function readDayRecords(
  context: AttendanceContext,
  branchId: string,
  workDate: string,
  employeeIds: string[],
  includeLogs: boolean,
) {
  const records = await readAttendanceRecords(
    context,
    branchId,
    [workDate],
    employeeIds,
    includeLogs,
  );
  return records(workDate);
}

function coverageOf(items: LeaveCoverage[] = []) {
  return {
    allDay: items.some((item) => item.shiftId === null),
    shifts: items.flatMap((item) =>
      item.shiftId && item.shiftName
        ? [{ id: item.shiftId, name: item.shiftName }]
        : [],
    ),
  };
}

const assigned = `EXISTS (SELECT 1 FROM employee_branches eb WHERE eb.business_id=e.business_id AND eb.employee_id=e.id AND eb.branch_id=?)`;
const isPastWorkDate = (workDate: string, timezone: string) =>
  workDate < bookingDateAt(Date.now(), timezone);

function attendanceStatusQuery(oneEmployee = false) {
  return `${approvedAttendanceLeave}, scheduled_shifts AS (
    SELECT DISTINCT s.employee_id,s.shift_id FROM employee_shift_assignment s
    WHERE s.business_id=?1 AND s.branch_id=?2 AND ${scheduledAssignments("?3", "?4")}${oneEmployee ? " AND s.employee_id=?5" : ""}
  ), attendance_status AS (
    SELECT e.id,e.employee_name AS name,e.employee_code AS code,
      (e.status='active' AND assignment.employee_id IS NOT NULL) AS activeAssignment,
      (SELECT json_group_array(q.shift_id ORDER BY q.shift_id) FROM scheduled_shifts q WHERE q.employee_id=e.id) AS schedule,
      CASE
        WHEN a.day_off=1 THEN 'day_off'
        WHEN ${recordedAttendancePresent} THEN 'present'
        WHEN ${approvedFullDayLeave}
          AND (a.id IS NOT NULL OR EXISTS (SELECT 1 FROM scheduled_shifts q WHERE q.employee_id=e.id)) THEN 'on_leave'
        WHEN ${recordedAttendanceAbsent} THEN 'absent'
        WHEN EXISTS (SELECT 1 FROM approved_leave l WHERE l.employee_id=e.id AND (
          EXISTS (SELECT 1 FROM scheduled_shifts q WHERE q.employee_id=e.id AND q.shift_id=l.shift_id)
          OR EXISTS (SELECT 1 FROM attendance_shift s WHERE s.business_id=e.business_id AND s.attendance_id=a.id AND s.is_recorded=1 AND s.shift_id=l.shift_id))) THEN 'on_leave'
        WHEN ${recordedAttendanceDayOff} THEN 'day_off'
        WHEN EXISTS (SELECT 1 FROM scheduled_shifts q WHERE q.employee_id=e.id) THEN 'unmarked'
        ELSE 'not_scheduled'
      END AS status
    FROM employee e
    LEFT JOIN employee_branches assignment ON assignment.business_id=e.business_id AND assignment.employee_id=e.id AND assignment.branch_id=?2
    LEFT JOIN attendance a ON a.business_id=e.business_id AND a.employee_id=e.id AND a.branch_id=?2 AND a.work_date=?3
    WHERE e.business_id=?1
      AND ${
        oneEmployee
          ? "e.id=?5"
          : `((e.status='active' AND assignment.employee_id IS NOT NULL) OR a.id IS NOT NULL
        OR EXISTS (SELECT 1 FROM scheduled_shifts q WHERE q.employee_id=e.id)
        OR EXISTS (SELECT 1 FROM approved_leave l WHERE l.employee_id=e.id))`
      }
  )`;
}

export async function employeeTodayAttendance(
  url: URL,
  context: AttendanceContext,
  employee: {
    id: string;
    primaryBranchId: string | null;
    branchIdsJson: string;
  },
) {
  const { raw, actor } = context;
  const assignedIds = new Set<string>(JSON.parse(employee.branchIdsJson));
  const visible = (await attendanceBranches(context)).filter((branch) =>
    assignedIds.has(branch.id),
  );
  const preferred = url.searchParams.get("branchId");
  const branch =
    visible.find((item) => item.id === preferred) ??
    visible.find((item) => item.id === employee.primaryBranchId) ??
    visible[0];
  if (!branch) return respond(null);
  const workDate = bookingDateAt(Date.now(), actor.timezone);
  const status = await sql(
    raw,
    `${attendanceStatusQuery(true)} SELECT status FROM attendance_status`,
    actor.businessId,
    branch.id,
    workDate,
    activeShiftIds(branch),
    employee.id,
  ).first<AttendanceStatus>("status");
  return respond({
    workDate,
    branch: { id: branch.id, name: branch.name },
    status: status ?? "not_scheduled",
  } satisfies EmployeeTodayAttendance);
}

function emptyAttendanceCounts(): AttendanceDayPage["counts"] {
  return {
    present: 0,
    absent: 0,
    day_off: 0,
    on_leave: 0,
    unmarked: 0,
    not_scheduled: 0,
    total: 0,
  };
}

export async function summarizeAttendance(
  url: URL,
  context: AttendanceContext,
) {
  const { raw, actor } = context;
  const branchId = url.searchParams.get("branchId");
  const branches = branchId
    ? [await chooseAttendanceBranch(context, branchId)]
    : (await attendanceBranches(context)).filter((branch) => branch.isActive);
  const workDate = bookingDateAt(Date.now(), actor.timezone);
  const counts = emptyAttendanceCounts();
  if (branches.length) {
    const query = `${attendanceStatusQuery()} SELECT status,COUNT(*) AS count FROM attendance_status GROUP BY status`;
    const results = await raw.batch<{
      status: AttendanceStatus;
      count: number;
    }>(
      branches.map((branch) =>
        sql(
          raw,
          query,
          actor.businessId,
          branch.id,
          workDate,
          activeShiftIds(branch),
        ),
      ),
    );
    for (const branch of results) {
      for (const { status, count } of branch.results) {
        counts[status] += count;
        counts.total += count;
      }
    }
  }
  return respond({
    workDate,
    branchCount: branches.length,
    counts,
  } satisfies AttendanceSummary);
}

export async function payrollAttendanceCounts(
  { raw, actor }: AttendanceContext,
  run: PayrollRun,
) {
  const approvedLeave = `SELECT 1 FROM leave_request r JOIN leave_request_branches b
    ON b.business_id=r.business_id AND b.leave_request_id=r.id AND b.branch_id=a.branch_id
    WHERE r.business_id=a.business_id AND r.employee_id=a.employee_id AND r.status='approved'
      AND r.from_date<=a.work_date AND r.to_date>=a.work_date`;
  const absent = recordedAttendanceAbsentWith(
    `EXISTS (${approvedLeave} AND r.shift_id=s.shift_id)`,
  );
  const { results } = await sql(
    raw,
    `WITH marked AS (
    SELECT p.id,CASE WHEN a.day_off=1 THEN 'day_off'
      WHEN ${recordedAttendancePresent} THEN 'present'
      WHEN EXISTS (${approvedLeave} AND r.shift_id IS NULL) THEN 'on_leave'
      WHEN ${absent} THEN 'absent' END AS status
    FROM payroll_payslip p JOIN employee e ON e.business_id=p.business_id AND e.id=p.employee_id
    JOIN attendance a ON a.business_id=p.business_id AND a.employee_id=p.employee_id AND a.branch_id=p.branch_id
      AND a.work_date>=?3 AND a.work_date<?4 WHERE p.business_id=?1 AND p.run_id=?2
  ) SELECT id,sum(status IS 'present') AS present,sum(status IS 'absent') AS absent FROM marked GROUP BY id`,
    actor.businessId,
    run.id,
    run.periodStart,
    run.periodEnd,
  ).all<{ id: string; present: number; absent: number }>();
  return respond(
    Object.fromEntries(
      results.map(({ id, ...counts }) => [id, counts]),
    ) satisfies PayrollAttendanceCounts,
  );
}

export async function payrollAttendanceMonth(
  context: AttendanceContext,
  run: PayrollRun,
  payslip: PayrollPayslip,
) {
  const { raw, actor, readOnly } = context;
  const branch = await chooseAttendanceBranch(context, payslip.branchId);
  const templates = shiftsIn(branch.encoded);
  const activeTemplates = branch.isActive
    ? templates.filter(({ isActive }) => isActive)
    : [];
  const dates: string[] = [];
  for (let date = run.periodStart; date < run.periodEnd; date = nextDate(date))
    dates.push(date);
  const dateBindings = [
    actor.businessId,
    branch.id,
    payslip.employeeId,
    run.periodStart,
    run.periodEnd,
  ] as const;
  const dailyScope =
    "a.business_id=?1 AND a.branch_id=?2 AND a.employee_id=?3 AND a.work_date>=?4 AND a.work_date<?5";
  const [statusRows, [attendance, recorded, leave]] = await Promise.all([
    raw.batch<{
      schedule: string;
      activeAssignment: number;
      status: AttendanceStatus;
    }>(
      dates.map((date) =>
        sql(
          raw,
          `${attendanceStatusQuery(true)} SELECT schedule,activeAssignment,status FROM attendance_status`,
          actor.businessId,
          branch.id,
          date,
          activeShiftIds(branch),
          payslip.employeeId,
        ),
      ),
    ),
    raw.batch([
      sql(
        raw,
        `SELECT a.work_date AS date,a.id,a.revision,a.day_off AS dayOff,a.note FROM attendance a WHERE ${dailyScope}`,
        ...dateBindings,
      ),
      sql(
        raw,
        `SELECT s.id,s.attendance_id AS attendanceId,s.shift_id AS shiftId,s.shift_name AS name,
        s.scheduled_start_at AS scheduledStartAt,s.scheduled_end_at AS scheduledEndAt,
        CASE WHEN s.day_off=1 THEN 'day_off' ELSE s.status END AS status,s.note
        FROM attendance_shift s JOIN attendance a ON a.business_id=s.business_id AND a.id=s.attendance_id
        WHERE ${dailyScope} AND s.is_recorded=1 ORDER BY s.scheduled_start_at,s.shift_id`,
        ...dateBindings,
      ),
      sql(
        raw,
        `SELECT r.employee_id AS employeeId,r.shift_id AS shiftId,r.shift_name AS shiftName,r.from_date AS fromDate,r.to_date AS toDate
        FROM leave_request r JOIN leave_request_branches b ON b.business_id=r.business_id AND b.leave_request_id=r.id
        WHERE r.business_id=?1 AND b.branch_id=?2 AND r.employee_id=?3 AND r.to_date>=?4 AND r.from_date<?5 AND r.status='approved'`,
        ...dateBindings,
      ),
    ]),
  ]);
  const byDate = new Map(
    (
      attendance.results as (Pick<
        DailyRecord,
        "id" | "revision" | "dayOff" | "note"
      > & { date: string })[]
    ).map((row) => [row.date, row]),
  );
  const byDay = groupBy(
    recorded.results as Omit<StoredShift, "isRecorded">[],
    (row) => row.attendanceId,
  );
  const leaveRows = leave.results as (LeaveCoverage & {
    fromDate: string;
    toDate: string;
  })[];
  const columns = new Map(
    templates
      .filter(({ isActive }) => isActive)
      .map((shift) => [
        shift.id,
        { id: shift.id, name: shift.name, isActive: Boolean(branch.isActive) },
      ]),
  );
  const days: PayrollAttendanceMonth["days"] = dates.map((date, index) => {
    const att = byDate.get(date);
    const status = statusRows[index].results[0];
    const scheduledShiftIds: string[] = JSON.parse(status?.schedule ?? "[]");
    const coverage = coverageOf(
      leaveRows.filter(
        ({ fromDate, toDate }) => fromDate <= date && toDate >= date,
      ),
    );
    const shifts = (byDay.get(att?.id ?? "") ?? []).map(
      ({ attendanceId, ...shift }) => ({
        ...shift,
        punches: [],
        workedMinutes: 0,
        missingCheckout: false,
      }),
    );
    for (const { shiftId, name } of shifts)
      if (!columns.has(shiftId))
        columns.set(shiftId, { id: shiftId, name, isActive: false });
    for (const item of coverage.shifts)
      if (!columns.has(item.id))
        columns.set(item.id, { ...item, isActive: false });
    const canBackfill =
      !readOnly &&
      activeTemplates.length > 0 &&
      Boolean(status?.activeAssignment) &&
      isPastWorkDate(date, actor.timezone);
    return {
      date,
      day: {
        employee: {
          id: payslip.employeeId,
          name: payslip.employeeName,
          code: payslip.employeeCode,
          hasPhoto: payslip.hasPhoto,
        },
        status: status?.status ?? "not_scheduled",
        revision: att?.revision ?? null,
        canEdit:
          !readOnly &&
          Boolean(
            att || (scheduledShiftIds.length && branch.isActive) || canBackfill,
          ),
        canBackfill,
        shifts,
        scheduledShiftIds,
        dayOff: Boolean(att?.dayOff),
        note: att?.note ?? null,
        onLeaveAllDay: coverage.allDay,
        onLeaveShifts: coverage.shifts,
        checkInTime: null,
        checkOutTime: null,
        isLateCheckIn: null,
        isEarlyCheckOut: null,
        history: [],
      },
    };
  });
  return respond({
    templates: activeTemplates,
    shiftColumns: [...columns.values()],
    days,
  } satisfies PayrollAttendanceMonth);
}

export async function listAttendanceDays(url: URL, context: AttendanceContext) {
  const { raw, actor, readOnly } = context;
  const branch = await chooseAttendanceBranch(
    context,
    url.searchParams.get("branchId"),
  );
  const workDate = dateValue(url.searchParams.get("workDate"));
  const templates = shiftsIn(branch.encoded);
  const includePunches = url.searchParams.get("punches") !== "0";
  const { page, limit, offset, search } = attendancePage(url);
  const statuses = url.searchParams.getAll("status").filter(Boolean);
  if (statuses.length > attendanceStatuses.length)
    invalid("Too many attendance status filters.");
  const statusFilter = statuses.length
    ? JSON.stringify(
        statuses.map((status) =>
          choice(status, "attendance status", attendanceStatuses),
        ),
      )
    : null;
  // The selected branch gates this historical read, including employees who have since transferred.
  const matches = attendanceStatusQuery();
  const filter = `(?6 IS NULL OR status IN (SELECT value FROM json_each(?6))) AND (name LIKE ?5 ESCAPE '\\' OR code LIKE ?5 ESCAPE '\\')`;
  const dateBindings = [actor.businessId, branch.id, workDate];
  const bindings = [
    ...dateBindings,
    activeShiftIds(branch),
    search,
    statusFilter,
  ];
  const [employees, summary, history] = await raw.batch([
    sql(
      raw,
      `${matches} SELECT * FROM attendance_status WHERE ${filter} ORDER BY name COLLATE NOCASE,id LIMIT ?7 OFFSET ?8`,
      ...bindings,
      limit,
      offset,
    ),
    sql(
      raw,
      `${matches} SELECT status,count(*) AS count,SUM(CASE WHEN ${filter} THEN 1 ELSE 0 END) AS matched
      FROM attendance_status GROUP BY status`,
      ...bindings,
    ),
    sql(
      raw,
      `${approvedAttendanceLeave} SELECT id,MIN(name) AS name FROM (
      SELECT s.shift_id AS id,s.shift_name AS name FROM attendance_shift s
      JOIN attendance a ON a.business_id=s.business_id AND a.id=s.attendance_id
      WHERE a.business_id=?1 AND a.branch_id=?2 AND a.work_date=?3 AND s.is_recorded=1
      UNION ALL SELECT shift_id,shift_name FROM approved_leave WHERE shift_id IS NOT NULL
    ) GROUP BY id ORDER BY name COLLATE NOCASE,id`,
      ...dateBindings,
    ),
  ]);
  const entries = employees.results as {
    id: string;
    name: string;
    code: string;
    activeAssignment: number;
    schedule: string;
    status: AttendanceStatus;
  }[];
  const employeeIds = entries.map((row) => row.id);
  const [records, photoRows] = await Promise.all([
    readDayRecords(context, branch.id, workDate, employeeIds, includePunches),
    sql(
      context.db,
      `SELECT id FROM employee WHERE business_id=? AND photo_id IS NOT NULL
      AND id IN (SELECT value FROM json_each(?))`,
      actor.businessId,
      JSON.stringify(employeeIds),
    ).all<{ id: string }>(),
  ]);
  const photoIds = new Set(photoRows.results.map((row) => row.id));
  const canBackfillBranch =
    !readOnly &&
    Boolean(branch.isActive) &&
    isPastWorkDate(workDate, actor.timezone) &&
    templates.some((shift) => shift.isActive);
  const rows: AttendanceDay[] = entries.map(
    ({ schedule, status, activeAssignment, ...employee }) => {
      const day = records.days.get(employee.id);
      const { allDay, shifts: onLeaveShifts } = coverageOf(
        records.leave.get(employee.id),
      );
      const history = records.logs.get(day?.id ?? "") ?? [];
      const byShift = groupBy(history, (log) => log.shiftId);
      const shifts = (records.shifts.get(day?.id ?? "") ?? [])
        .filter((shift) => shift.isRecorded)
        .map(({ isRecorded, attendanceId, ...shift }) => {
          const punches = activePunches(byShift.get(shift.id) ?? []);
          return { ...shift, punches, ...punchSummary(punches) };
        });
      const scheduledShiftIds: string[] = JSON.parse(schedule);
      const canBackfill = canBackfillBranch && Boolean(activeAssignment);
      return {
        employee: { ...employee, hasPhoto: photoIds.has(employee.id) },
        revision: day?.revision ?? null,
        canEdit:
          !readOnly &&
          Boolean(
            day || (scheduledShiftIds.length && branch.isActive) || canBackfill,
          ),
        canBackfill,
        status,
        dayOff: Boolean(day?.dayOff),
        note: day?.note ?? null,
        shifts,
        scheduledShiftIds,
        onLeaveAllDay: allDay,
        onLeaveShifts,
        checkInTime: includePunches ? (day?.checkInTime ?? null) : null,
        checkOutTime: includePunches ? (day?.checkOutTime ?? null) : null,
        isLateCheckIn:
          !includePunches || day?.isLateCheckIn == null
            ? null
            : Boolean(day.isLateCheckIn),
        isEarlyCheckOut:
          !includePunches || day?.isEarlyCheckOut == null
            ? null
            : Boolean(day.isEarlyCheckOut),
        history: history.map(({ attendanceId, ...item }) => item),
      };
    },
  );
  const counts = emptyAttendanceCounts();
  let total = 0;
  for (const group of summary.results as {
    status: AttendanceStatus;
    count: number;
    matched: number;
  }[]) {
    counts[group.status] = group.count;
    counts.total += group.count;
    total += group.matched;
  }
  const historicNames = new Map(
    (history.results as { id: string; name: string }[]).map((shift) => [
      shift.id,
      shift.name,
    ]),
  );
  const shiftColumns: AttendanceDayPage["shiftColumns"] = [];
  for (const template of templates) {
    if (!template.isActive && !historicNames.has(template.id)) continue;
    shiftColumns.push({
      id: template.id,
      name: historicNames.get(template.id) ?? template.name,
      isActive: Boolean(branch.isActive && template.isActive),
    });
    historicNames.delete(template.id);
  }
  for (const [id, name] of historicNames)
    shiftColumns.push({ id, name, isActive: false });
  return respond({
    branchId: branch.id,
    rows,
    page,
    total,
    counts,
    shiftColumns,
  } satisfies AttendanceDayPage);
}

type ShiftDraft = Pick<StoredShift, "shiftId" | "status" | "note"> & {
  punches?: unknown[];
};
type EditedShift = StoredShift & { punches: AttendancePunch[] };

function readShifts(input: unknown, marksOnly: boolean): ShiftDraft[] {
  const shifts = list(input, "shifts", 100).map((value) => {
    const row = object(value);
    return {
      shiftId: recordId(row.shiftId, "shift"),
      status: choice(row.status, "shift status", attendanceMarks),
      note: optionalText(row.note, "shift note"),
      punches: marksOnly ? undefined : list(row.punches, "punches", 60),
    };
  });
  if (new Set(shifts.map((shift) => shift.shiftId)).size !== shifts.length)
    invalid("Select each shift only once.");
  return shifts;
}

function readBulkMarks(body: Record<string, unknown>) {
  if (body.shiftMarks === undefined) {
    const status = choice(body.mark, "mark", attendanceMarks);
    if (status === "day_off") return { wholeDayOff: true, marks: [] };
    const marks = list(body.shiftIds, "shifts", 100).map((id) => ({
      shiftId: recordId(id, "shift"),
      status,
    }));
    if (
      !marks.length ||
      new Set(marks.map((mark) => mark.shiftId)).size !== marks.length
    )
      invalid("Select distinct shifts.");
    return { wholeDayOff: false, marks };
  }
  const marks = list(body.shiftMarks, "shift marks", 100).map((value) => {
    const item = object(value);
    return {
      shiftId: recordId(item.shiftId, "shift"),
      status: choice(item.status, "shift status", attendanceMarks),
    };
  });
  if (
    !marks.length ||
    new Set(marks.map((mark) => mark.shiftId)).size !== marks.length
  )
    invalid("Select distinct shifts.");
  return { wholeDayOff: false, marks };
}

function editPunches(
  drafts: unknown[] | undefined,
  existing: AttendancePunch[],
  shift: StoredShift,
  timezone: string,
  correction: string | null,
) {
  if (!drafts) return { punches: existing, changes: [] };
  const byId = new Map(existing.map((event) => [event.id, event]));
  const changes: (Pick<
    StoredLog,
    "id" | "type" | "occurredAt" | "correctionOfId" | "note"
  > & { shiftId: string })[] = [];
  const punches = drafts.map((value) => {
    const row = object(value);
    const id = row.id ? recordId(row.id, "punch") : null;
    const previous = id ? byId.get(id) : undefined;
    if (id && !previous)
      invalid(
        "This punch does not belong to this shift or has already been corrected.",
      );
    if (id) byId.delete(id);
    const type = choice(row.type, "punch type", punchTypes);
    const local = typeof row.localTime === "string" ? row.localTime : "";
    const [date, time] = local.split("T");
    const occurredAt = /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}$/.test(local)
      ? localInstant(date, time, timezone)
      : null;
    if (!occurredAt) invalid("Enter a valid local punch date and time.");
    if (previous?.type === type && previous.occurredAt === occurredAt)
      return previous;
    if (previous && !correction)
      invalid("Enter a reason for correcting punches.");
    const punch = { id: newId("punch"), type, occurredAt };
    changes.push({
      ...punch,
      shiftId: shift.id,
      correctionOfId: id,
      note: id ? correction : null,
    });
    return punch;
  });
  for (const id of byId.keys()) {
    if (!correction) invalid("Enter a reason for correcting punches.");
    changes.push({
      id: newId("punch"),
      type: "void",
      occurredAt: null,
      shiftId: shift.id,
      correctionOfId: id,
      note: correction,
    });
  }
  punches.sort((left, right) =>
    left.occurredAt.localeCompare(right.occurredAt),
  );
  punchSummary(punches);
  return { punches, changes };
}

function plannedShift(
  branch: AttendanceBranch,
  shiftId: string,
  date: string,
  timezone: string,
  attendanceId: string,
) {
  const template = shiftsIn(branch.encoded).find(
    (shift) => shift.id === shiftId && shift.isActive,
  );
  if (!template || !branch.isActive)
    invalid("Select an active shift from this branch.");
  const scheduledStartAt = localInstant(date, template.startTime, timezone);
  const scheduledEndAt = localInstant(
    template.endsNextDay ? nextDate(date) : date,
    template.endTime,
    timezone,
  );
  if (
    !scheduledStartAt ||
    !scheduledEndAt ||
    scheduledEndAt <= scheduledStartAt
  )
    invalid("This shift has an invalid schedule for the work date.");
  return {
    id: newId("ashift"),
    shiftId,
    attendanceId,
    name: template.name,
    scheduledStartAt,
    scheduledEndAt,
  };
}

function dailyPunches(shifts: EditedShift[]) {
  const ordered = shifts
    .filter((shift) => shift.isRecorded)
    .sort(
      (a, b) =>
        a.scheduledStartAt.localeCompare(b.scheduledStartAt) ||
        a.shiftId.localeCompare(b.shiftId),
    );
  const punches = ordered
    .flatMap((shift) => shift.punches)
    .sort((a, b) => a.occurredAt.localeCompare(b.occurredAt));
  const first = ordered[0];
  const last = ordered.at(-1);
  const firstIn = first?.punches[0];
  const lastOut = last?.punches.at(-1);
  return {
    checkInTime:
      punches.find((punch) => punch.type === "check_in")?.occurredAt ?? null,
    checkOutTime:
      punches.filter((punch) => punch.type === "check_out").at(-1)
        ?.occurredAt ?? null,
    isLateCheckIn:
      firstIn && first ? firstIn.occurredAt > first.scheduledStartAt : null,
    isEarlyCheckOut:
      lastOut?.type === "check_out" && last
        ? lastOut.occurredAt < last.scheduledEndAt
        : null,
  };
}

async function readAttendanceWriteData(
  context: AttendanceContext,
  branch: AttendanceBranch,
  workDates: string[],
  employeeIds: string[],
) {
  const { raw, actor } = context;
  const ids = JSON.stringify(employeeIds);
  const [records, schedules, activeAssignments] = await Promise.all([
    readAttendanceRecords(context, branch.id, workDates, employeeIds),
    sql(
      raw,
      `SELECT DISTINCT d.value AS workDate,s.employee_id AS employeeId,s.shift_id AS shiftId FROM employee_shift_assignment s
      JOIN json_each(?3) d ON ${scheduledAssignments("d.value", "?5")}
      WHERE s.business_id=?1 AND s.branch_id=?2 AND s.employee_id IN (SELECT value FROM json_each(?4))`,
      actor.businessId,
      branch.id,
      JSON.stringify(workDates),
      ids,
      activeShiftIds(branch),
    ).all<{ workDate: string; employeeId: string; shiftId: string }>(),
    sql(
      raw,
      `SELECT e.id FROM employee e WHERE e.business_id=? AND e.status='active'
      AND e.id IN (SELECT value FROM json_each(?)) AND ${assigned}`,
      actor.businessId,
      ids,
      branch.id,
    ).all<{ id: string }>(),
  ]);
  return {
    records,
    schedulesByDate: groupBy(schedules.results, (row) => row.workDate),
    activeAssignments: new Set(activeAssignments.results.map(({ id }) => id)),
  };
}

type AttendanceInput = {
  employeeId: string;
  revision: unknown;
  bulkUpdate: ReturnType<typeof readBulkMarks> | null;
};

function planAttendanceWrite(
  { actor }: AttendanceContext,
  branch: AttendanceBranch,
  workDate: string,
  body: Record<string, unknown>,
  bulk: boolean,
  inputs: AttendanceInput[],
  data: Awaited<ReturnType<typeof readAttendanceWriteData>>,
) {
  const perEmployee =
    bulk && body.shiftMarks === undefined && body.mark === undefined;
  const marksOnly =
    perEmployee || body.shiftMarks !== undefined || body.marksOnly === true;
  const allowBackfill =
    body.backfill === true &&
    marksOnly &&
    branch.isActive &&
    isPastWorkDate(workDate, actor.timezone);
  const employeeIds = inputs.map((input) => input.employeeId);
  const records = data.records(workDate);
  const { activeAssignments } = data;
  const scheduleByEmployee = groupBy(
    data.schedulesByDate.get(workDate) ?? [],
    (row) => row.employeeId,
  );
  const newRecords = employeeIds.filter((id) => !records.days.has(id));
  if (newRecords.length && !branch.isActive)
    missing("Employee assignment at this active branch");
  const needsAssignment = newRecords.filter(
    (id) => !scheduleByEmployee.has(id),
  );
  if (needsAssignment.some((id) => !activeAssignments.has(id)))
    missing("Employee assignment at this active branch");
  const requiredAssignments = new Set(needsAssignment);
  const individualShifts = bulk ? [] : readShifts(body.shifts, marksOnly);
  const correction =
    bulk || marksOnly
      ? null
      : optionalText(body.correctionNote, "correction reason");
  const allLogs: ReturnType<typeof editPunches>["changes"] = [];
  const allShifts: EditedShift[] = [];
  const days = inputs.map((input) => {
    const { bulkUpdate } = input;
    const day = records.days.get(input.employeeId);
    if ((day?.revision ?? null) !== input.revision)
      conflict("Attendance changed. Refresh and try again.");
    const id = day?.id ?? newId("att");
    const previous = records.shifts.get(id) ?? [];
    const scheduled = new Set(
      scheduleByEmployee.get(input.employeeId)?.map((shift) => shift.shiftId),
    );
    const wasRecorded = (shiftId: string) =>
      previous.some((shift) => shift.shiftId === shiftId && shift.isRecorded);
    const byShift = groupBy(records.logs.get(id) ?? [], (log) => log.shiftId);
    const snapshot = new Map(previous.map((shift) => [shift.shiftId, shift]));
    const dayOff = bulkUpdate?.wholeDayOff ?? boolean(body.dayOff, "day off");
    const coverage = coverageOf(records.leave.get(input.employeeId));
    if (
      dayOff &&
      !scheduled.size &&
      !day?.dayOff &&
      !previous.some((shift) => shift.isRecorded)
    )
      conflict(
        "This employee has no scheduled shifts on the work date.",
        "EMPLOYEE_SHIFT_NOT_SCHEDULED",
      );
    if (
      dayOff &&
      (coverage.allDay ||
        coverage.shifts.some(
          (shift) => scheduled.has(shift.id) || wasRecorded(shift.id),
        ))
    )
      conflict("Cancel the approved leave before marking a day off.");
    const drafts = new Map<string, ShiftDraft>();
    if (bulkUpdate?.marks.length) {
      for (const shift of previous.filter((item) => item.isRecorded))
        drafts.set(shift.shiftId, shift);
      if (day?.dayOff && (perEmployee || body.shiftMarks !== undefined)) {
        // A cell edit replaces the whole-day mark only for the shifts it touches.
        for (const shiftId of scheduled) {
          drafts.set(shiftId, {
            shiftId,
            status: "day_off",
            note: null,
          });
        }
      }
      for (const { shiftId, status } of bulkUpdate.marks)
        drafts.set(shiftId, {
          shiftId,
          status,
          note: snapshot.get(shiftId)?.note ?? null,
        });
    } else if (!bulk) {
      for (const shift of individualShifts) drafts.set(shift.shiftId, shift);
    }
    if (dayOff && drafts.size)
      invalid("Clear the shift marks before marking a day off.");
    if (!dayOff && !drafts.size && !day)
      invalid("Select a shift or mark a day off.");
    const edited: EditedShift[] = [];
    for (const old of previous) {
      if (drafts.has(old.shiftId)) continue;
      if (!marksOnly && activePunches(byShift.get(old.id) ?? []).length)
        conflict("Correct existing punches before clearing a shift.");
      edited.push({ ...old, isRecorded: 0, punches: [] });
    }
    for (const draft of drafts.values()) {
      const old = snapshot.get(draft.shiftId);
      const backfill = !old?.isRecorded && !scheduled.has(draft.shiftId);
      if (backfill) {
        if (!allowBackfill || !activeAssignments.has(input.employeeId))
          conflict(
            "This employee is not scheduled for the selected shift and work date.",
            "EMPLOYEE_SHIFT_NOT_SCHEDULED",
          );
        requiredAssignments.add(input.employeeId);
      }
      if (
        (coverage.allDay ||
          coverage.shifts.some((shift) => shift.id === draft.shiftId)) &&
        (backfill || draft.status !== "absent")
      )
        conflict(
          backfill
            ? "Cancel the approved leave before backdating attendance for this shift."
            : "Cancel the approved leave before marking this shift present or Day Off.",
        );
      const planned = old?.isRecorded
        ? old
        : plannedShift(branch, draft.shiftId, workDate, actor.timezone, id);
      const template = old ?? planned;
      const shift = {
        ...template,
        status: draft.status,
        note: draft.note,
        isRecorded: 1,
      };
      const existingPunches = activePunches(byShift.get(shift.id) ?? []);
      if (marksOnly) {
        edited.push({
          ...shift,
          punches: draft.status === "present" ? existingPunches : [],
        });
        continue;
      }
      const { punches, changes } = editPunches(
        draft.punches,
        existingPunches,
        shift,
        actor.timezone,
        correction,
      );
      if (draft.status !== "present" && punches.length)
        conflict(
          "Correct existing punches before marking a shift absent or Day Off.",
        );
      allLogs.push(...changes);
      edited.push({ ...shift, punches });
    }
    allShifts.push(...edited);
    return {
      id,
      employeeId: input.employeeId,
      workDate,
      revision: newId("rev"),
      dayOff,
      note: bulk
        ? (day?.note ?? null)
        : optionalText(body.note, "attendance note"),
      ...dailyPunches(edited),
    };
  });
  return { days, allShifts, allLogs, requiredAssignments };
}

async function commitAttendanceWrites(
  context: AttendanceContext,
  version: number | null,
  branch: AttendanceBranch,
  plans: ReturnType<typeof planAttendanceWrite>[],
) {
  const { raw, actor } = context;
  const days = plans.flatMap((plan) => plan.days);
  const allShifts = plans.flatMap((plan) => plan.allShifts);
  const allLogs = plans.flatMap((plan) => plan.allLogs);
  const requiredAssignments = new Set(
    plans.flatMap((plan) => [...plan.requiredAssignments]),
  );
  await commitAttendance(
    context,
    version,
    [branch.id],
    [
      sql(
        raw,
        `INSERT INTO attendance(id,business_id,employee_id,branch_id,work_date,day_off,check_in_time,check_out_time,
      is_late_check_in,is_early_check_out,note,revision,created_by_user_id,updated_by_user_id)
      SELECT value->>'id',?,value->>'employeeId',?,value->>'workDate',value->>'dayOff',value->>'checkInTime',value->>'checkOutTime',
        value->>'isLateCheckIn',value->>'isEarlyCheckOut',value->>'note',value->>'revision',?,? FROM json_each(?) WHERE true
      ON CONFLICT(id) DO UPDATE SET day_off=excluded.day_off,check_in_time=excluded.check_in_time,check_out_time=excluded.check_out_time,
        is_late_check_in=excluded.is_late_check_in,is_early_check_out=excluded.is_early_check_out,note=excluded.note,
        revision=excluded.revision,updated_by_user_id=excluded.updated_by_user_id,updated_at=CURRENT_TIMESTAMP`,
        actor.businessId,
        branch.id,
        actor.userId,
        actor.userId,
        JSON.stringify(days),
      ),
      sql(
        raw,
        `INSERT INTO attendance_shift(id,business_id,attendance_id,shift_id,shift_name,scheduled_start_at,scheduled_end_at,status,note,is_recorded,day_off)
      SELECT value->>'id',?,value->>'attendanceId',value->>'shiftId',value->>'name',value->>'scheduledStartAt',value->>'scheduledEndAt',
        CASE WHEN value->>'status'='day_off' THEN 'absent' ELSE value->>'status' END,
        value->>'note',value->>'isRecorded',value->>'status'='day_off' FROM json_each(?) WHERE true
      ON CONFLICT(attendance_id,shift_id) DO UPDATE SET status=excluded.status,note=excluded.note,is_recorded=excluded.is_recorded,day_off=excluded.day_off`,
        actor.businessId,
        JSON.stringify(allShifts.map(({ punches, ...shift }) => shift)),
      ),
      ...(allLogs.length
        ? [
            sql(
              raw,
              `INSERT INTO attendance_log(id,business_id,attendance_id,attendance_shift_id,event_type,occurred_at,recorded_by_user_id,correction_of_id,note)
      SELECT j.value->>'id',s.business_id,s.attendance_id,s.id,j.value->>'type',j.value->>'occurredAt',?,j.value->>'correctionOfId',j.value->>'note'
      FROM json_each(?) j JOIN attendance_shift s ON s.id=j.value->>'shiftId' AND s.business_id=?`,
              actor.userId,
              JSON.stringify(allLogs),
              actor.businessId,
            ),
          ]
        : []),
    ],
    `EXISTS (SELECT 1 FROM branches b WHERE b.business_id=businesses.id AND b.id=? AND b.attendance_settings_json=? AND b.is_active=?)
      AND NOT EXISTS (SELECT 1 FROM json_each(?) required WHERE NOT EXISTS (
        SELECT 1 FROM employee e WHERE e.business_id=businesses.id AND e.id=required.value AND e.status='active' AND ${assigned}))`,
    [
      branch.id,
      branch.encoded,
      branch.isActive,
      JSON.stringify([...requiredAssignments]),
      branch.id,
    ],
  );
  return respond({ saved: days.length });
}

export async function saveAttendanceDays(
  request: Request,
  context: AttendanceContext,
  bulk: boolean,
) {
  const body = await bodyOf(request);
  const version = await attendanceRevision(context);
  const branch = await chooseAttendanceBranch(
    context,
    body.branchId,
    !body.branchId,
  );
  const workDate = dateValue(body.workDate);
  const perEmployee =
    bulk && body.shiftMarks === undefined && body.mark === undefined;
  const commonMarks = bulk && !perEmployee ? readBulkMarks(body) : null;
  const inputs = (
    bulk ? list(body.records, "employees", 100).map(object) : [body]
  ).map((input) => ({
    employeeId: recordId(input.employeeId, "employee"),
    revision: input.revision ?? null,
    bulkUpdate: perEmployee
      ? readBulkMarks({ shiftMarks: input.shiftMarks })
      : commonMarks,
  }));
  const employeeIds = inputs.map(({ employeeId }) => employeeId);
  if (!inputs.length || new Set(employeeIds).size !== inputs.length)
    invalid("Select distinct employees.");
  const data = await readAttendanceWriteData(
    context,
    branch,
    [workDate],
    employeeIds,
  );
  return commitAttendanceWrites(context, version, branch, [
    planAttendanceWrite(context, branch, workDate, body, bulk, inputs, data),
  ]);
}

export async function saveAttendanceDates(
  request: Request,
  context: AttendanceContext,
) {
  const body = await bodyOf(request);
  const employeeId = recordId(body.employeeId, "employee");
  const entries = list(body.dates, "work dates", 31).map((value) => {
    const entry = object(value);
    return {
      workDate: dateValue(entry.workDate),
      revision: entry.revision ?? null,
    };
  });
  const workDates = entries.map(({ workDate }) => workDate);
  if (!workDates.length || new Set(workDates).size !== workDates.length)
    invalid("Select distinct work dates.");
  const bulkUpdate = readBulkMarks({
    shiftMarks: [{ shiftId: body.shiftId, status: body.status }],
  });
  const version = await attendanceRevision(context);
  const branch = await chooseAttendanceBranch(
    context,
    body.branchId,
    !body.branchId,
  );
  const data = await readAttendanceWriteData(context, branch, workDates, [
    employeeId,
  ]);
  const plans = entries.map(({ workDate, revision }) =>
    planAttendanceWrite(
      context,
      branch,
      workDate,
      { backfill: true },
      true,
      [{ employeeId, revision, bulkUpdate }],
      data,
    ),
  );
  return commitAttendanceWrites(context, version, branch, plans);
}
