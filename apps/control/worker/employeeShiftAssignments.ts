import { bookingDateAt } from "../../../shared/booking";
import {
  maxBulkShiftEmployees,
  shiftWeekdays,
  type EmployeeShiftAssignment,
  type EmployeeShiftAssignmentPage,
  type EmployeeShiftBulkResult,
} from "../../../shared/employeeAttendance";
import {
  attendanceOptions,
  attendancePage,
  attendanceRevision,
  chooseAttendanceBranch,
  commitAttendance,
  dateValue,
  shiftsIn,
  type AttendanceBranch,
  type AttendanceContext,
} from "./attendanceAccess";
import { leavePeople } from "./employeeLeave";
import {
  bodyOf,
  choice,
  conflict,
  invalid,
  list,
  missing,
  newId,
  recordId,
  respond,
  sql,
} from "./posApiCore";

export const activeShiftIds = (branch: AttendanceBranch) =>
  JSON.stringify(
    shiftsIn(branch.encoded)
      .filter((shift) => shift.isActive)
      .map((shift) => shift.id),
  );

// The work date belongs to the local day on which the shift starts, including for overnight shifts.
export function scheduledAssignments(workDate: string, shiftIds: string) {
  return `s.effective_from<=${workDate} AND (s.effective_to IS NULL OR s.effective_to>=${workDate})
    AND (s.retired_on IS NULL OR s.retired_on>${workDate})
    AND (s.weekdays_mask & (1 << ((CAST(strftime('%w',${workDate}) AS INTEGER)+6)%7)))<>0
    AND s.shift_id IN (SELECT value FROM json_each(${shiftIds}))
    AND (s.retired_on IS NOT NULL OR EXISTS (
      SELECT 1 FROM employee_branches eb JOIN employee e ON e.business_id=eb.business_id AND e.id=eb.employee_id
      WHERE eb.business_id=s.business_id AND eb.branch_id=s.branch_id AND eb.employee_id=s.employee_id AND e.status='active'))`;
}

const columns = `s.id,s.employee_id AS employeeId,s.shift_id AS shiftId,s.shift_name AS shiftName,
  s.weekdays_mask AS weekdaysMask,s.effective_from AS effectiveFrom,s.effective_to AS effectiveTo,s.retired_on AS retiredOn,s.revision`;
type AssignmentRow = Omit<
  EmployeeShiftAssignment,
  "employee" | "branch" | "weekdays" | "canEdit"
> & { employeeId: string; weekdaysMask: number };
const branchMembership = `NOT EXISTS (SELECT 1 FROM json_each(?) selected WHERE NOT EXISTS (
  SELECT 1 FROM employee_branches eb JOIN employee e ON e.business_id=eb.business_id AND e.id=eb.employee_id
  WHERE eb.business_id=? AND eb.branch_id=? AND eb.employee_id=selected.value AND e.status='active'))`;

export async function listShiftAssignments(
  url: URL,
  context: AttendanceContext,
) {
  const branch = await chooseAttendanceBranch(
    context,
    url.searchParams.get("branchId"),
  );
  return assignmentPage(url, context, { branchId: branch.id });
}

export function listEmployeeShiftAssignments(
  url: URL,
  context: AttendanceContext,
  employeeId: string,
) {
  return assignmentPage(url, context, { employeeId });
}

async function assignmentPage(
  url: URL,
  { db, raw, actor, readOnly }: AttendanceContext,
  scope: { branchId: string } | { employeeId: string },
) {
  // The branch directory includes historical employees. A profile only exposes branches visible to the viewer.
  const byBranch = "branchId" in scope;
  const database = byBranch ? raw : db;
  const { page, limit, offset, search } = attendancePage(url);
  const query = `FROM employee_shift_assignment s JOIN employee e ON e.business_id=s.business_id AND e.id=s.employee_id
    JOIN branches b ON b.business_id=s.business_id AND b.id=s.branch_id
    LEFT JOIN employee_branches eb ON eb.business_id=s.business_id AND eb.branch_id=s.branch_id AND eb.employee_id=s.employee_id
    WHERE s.business_id=? AND ${byBranch ? "s.branch_id=? AND (e.employee_name LIKE ? ESCAPE '\\' OR e.employee_code LIKE ? ESCAPE '\\')" : "s.employee_id=?"}`;
  const bindings = [
    actor.businessId,
    ...(byBranch ? [scope.branchId, search, search] : [scope.employeeId]),
  ];
  const now = bookingDateAt(Date.now(), actor.timezone);
  const [listed, count] = await database.batch([
    sql(
      database,
      `SELECT ${columns},e.employee_name AS name,e.employee_code AS code,b.id AS branchId,b.name AS branchName,
      (SELECT template.value->>'name' FROM json_each(b.attendance_settings_json,'$.shifts') template WHERE template.value->>'id'=s.shift_id) AS templateName,
      (b.is_active=1 AND e.status='active' AND eb.employee_id IS NOT NULL) AS eligible
      ${query} ORDER BY (s.retired_on IS NOT NULL OR COALESCE(s.effective_to<?,0)),e.employee_name COLLATE NOCASE,s.effective_from DESC,s.shift_name COLLATE NOCASE,s.id LIMIT ? OFFSET ?`,
      ...bindings,
      now,
      limit,
      offset,
    ),
    sql(database, `SELECT count(*) AS total ${query}`, ...bindings),
  ]);
  const assignments = (
    listed.results as (AssignmentRow & {
      name: string;
      code: string;
      branchId: string;
      branchName: string;
      templateName: string | null;
      eligible: number;
    })[]
  ).map(
    ({
      employeeId,
      name,
      code,
      branchId,
      branchName,
      templateName,
      eligible,
      weekdaysMask,
      ...row
    }): EmployeeShiftAssignment => ({
      ...row,
      shiftName: templateName ?? row.shiftName,
      employee: { id: employeeId, name, code },
      branch: { id: branchId, name: branchName },
      weekdays: shiftWeekdays.filter(
        (_, index) => (weekdaysMask & (1 << index)) !== 0,
      ),
      canEdit: !readOnly && Boolean(eligible && !row.retiredOn),
    }),
  );
  return respond({
    assignments,
    page,
    total: (count.results[0] as { total: number }).total,
  } satisfies EmployeeShiftAssignmentPage);
}

const dayMilliseconds = 86400000;
const timestamp = (date: string) => Date.parse(`${date}T00:00:00Z`);
const inclusiveEnd = (date: string | null) =>
  date ? timestamp(date) + dayMilliseconds : Infinity;
function includesWeekday(start: number, end: number, mask: number) {
  for (let day = 0; day < 7 && start < end; day++, start += dayMilliseconds) {
    const weekday = (new Date(start).getUTCDay() + 6) % 7;
    if (mask & (1 << weekday)) return true;
  }
  return false;
}

function scheduleInput(body: Record<string, unknown>) {
  const effectiveFrom = dateValue(body.effectiveFrom, "start date");
  const effectiveTo = body.effectiveTo
    ? dateValue(body.effectiveTo, "end date")
    : null;
  if (effectiveTo && effectiveTo < effectiveFrom)
    invalid("End date must be on or after the start date.");
  const weekdays = new Set(
    list(body.weekdays, "weekdays", 7).map((day) =>
      choice(day, "weekday", shiftWeekdays),
    ),
  );
  if (!weekdays.size) invalid("Select at least one weekday.");
  const weekdaysMask = shiftWeekdays.reduce(
    (mask, day, index) => (weekdays.has(day) ? mask | (1 << index) : mask),
    0,
  );
  if (
    !includesWeekday(
      timestamp(effectiveFrom),
      inclusiveEnd(effectiveTo),
      weekdaysMask,
    )
  )
    invalid("Select a weekday that occurs within the effective dates.");
  return { effectiveFrom, effectiveTo, weekdaysMask };
}

async function saveShiftAssignments(
  request: Request,
  url: URL,
  context: AttendanceContext,
  id?: string,
  bulk = false,
) {
  const { raw, actor } = context;
  const body = await bodyOf(request);
  const branchId = url.searchParams.get("branchId");
  const version = await attendanceRevision(context);
  const branch = await chooseAttendanceBranch(context, branchId, true);
  const prior = id
    ? await sql(
        raw,
        `SELECT ${columns} FROM employee_shift_assignment s WHERE s.business_id=? AND s.branch_id=? AND s.id=?`,
        actor.businessId,
        branch.id,
        id,
      ).first<AssignmentRow>()
    : null;
  if (id && !prior) missing("Shift assignment");
  if (prior && (prior.revision !== body.revision || prior.retiredOn))
    conflict("This shift assignment changed. Refresh and try again.");
  const allEmployees = bulk && body.allEmployees === true;
  if (
    bulk &&
    (allEmployees
      ? body.employeeIds !== undefined
      : body.excludedEmployeeIds !== undefined ||
        (body.allEmployees !== undefined && body.allEmployees !== false))
  )
    invalid("Choose one way to select employees.");
  let employeeIds: string[];
  if (allEmployees) {
    const excluded = body.excludedEmployeeIds ?? [];
    if (!Array.isArray(excluded)) invalid("Invalid excluded employees.");
    const { results } = await sql(
      raw,
      `SELECT e.id FROM employee_branches eb
        JOIN employee e ON e.business_id=eb.business_id AND e.id=eb.employee_id
        WHERE eb.business_id=? AND eb.branch_id=? AND e.status='active'
        AND e.id NOT IN (SELECT value FROM json_each(?))`,
      actor.businessId,
      branch.id,
      JSON.stringify(excluded.map((item) => recordId(item, "employee"))),
    ).all<{ id: string }>();
    employeeIds = results.map(({ id }) => id);
  } else if (bulk) {
    employeeIds = list(body.employeeIds, "employees", maxBulkShiftEmployees).map(
      (item) => recordId(item, "employee"),
    );
  } else {
    employeeIds = [prior?.employeeId ?? recordId(body.employeeId, "employee")];
  }
  if (!employeeIds.length) invalid("Select at least one employee.");
  if (new Set(employeeIds).size !== employeeIds.length)
    invalid("Select distinct employees.");
  const employeesJson = JSON.stringify(employeeIds);
  const eligibleArgs = [employeesJson, actor.businessId, branch.id];
  if (
    !(await sql(
      raw,
      `SELECT 1 WHERE ${branchMembership}`,
      ...eligibleArgs,
    ).first())
  )
    missing("Active employee assigned to this branch");
  const guard = `${branchMembership} AND EXISTS (SELECT 1 FROM branches b WHERE b.business_id=? AND b.id=? AND b.is_active=1 AND b.attendance_settings_json=?)`;
  const guardArgs = [
    ...eligibleArgs,
    actor.businessId,
    branch.id,
    branch.encoded,
  ];
  if (prior && body.action === "end") {
    const today = bookingDateAt(Date.now(), actor.timezone);
    if (prior.effectiveTo && prior.effectiveTo < today)
      conflict("This shift assignment has already ended.");
    await commitAttendance(
      context,
      version,
      [branch.id],
      [
        sql(
          raw,
          `UPDATE employee_shift_assignment
      SET retired_on=?,revision=?,updated_by_user_id=?,updated_at=CURRENT_TIMESTAMP WHERE business_id=? AND branch_id=? AND id=?`,
          today,
          newId("rev"),
          actor.userId,
          actor.businessId,
          branch.id,
          id,
        ),
      ],
      guard,
      guardArgs,
    );
    return respond({ saved: 1 });
  }

  const shiftIds = prior
    ? [prior.shiftId]
    : list(body.shiftIds, "shifts", 100).map((shift) =>
        recordId(shift, "shift"),
      );
  if (!shiftIds.length || new Set(shiftIds).size !== shiftIds.length)
    invalid("Select distinct shifts.");
  const templates = new Map(
    shiftsIn(branch.encoded)
      .filter((shift) => shift.isActive)
      .map((shift) => [shift.id, shift]),
  );
  if (!prior && shiftIds.some((shift) => !templates.has(shift)))
    invalid("Select active shifts from this branch.");
  const schedule = scheduleInput(body);
  const overlaps = await sql(
    raw,
    `SELECT ${columns} FROM employee_shift_assignment s
    WHERE s.business_id=? AND s.branch_id=? AND s.employee_id IN (SELECT value FROM json_each(?))
    AND s.id<>? AND s.shift_id IN (SELECT value FROM json_each(?))
    AND (s.weekdays_mask & ?)<>0 AND (? IS NULL OR s.effective_from<=?)
    AND (s.effective_to IS NULL OR s.effective_to>=?)
    AND (s.retired_on IS NULL OR s.retired_on>?)`,
    actor.businessId,
    branch.id,
    employeesJson,
    prior?.id ?? "",
    JSON.stringify(shiftIds),
    schedule.weekdaysMask,
    schedule.effectiveTo,
    schedule.effectiveTo,
    schedule.effectiveFrom,
    schedule.effectiveFrom,
  ).all<AssignmentRow>();
  const skippedShifts = new Map<string, Set<string>>();
  for (const row of overlaps.results) {
    if (
      !includesWeekday(
        Math.max(
          timestamp(schedule.effectiveFrom),
          timestamp(row.effectiveFrom),
        ),
        Math.min(
          inclusiveEnd(schedule.effectiveTo),
          inclusiveEnd(row.effectiveTo),
          row.retiredOn ? timestamp(row.retiredOn) : Infinity,
        ),
        schedule.weekdaysMask & row.weekdaysMask,
      )
    )
      continue;
    if (!bulk)
      conflict(
        "A shift assignment already covers these weekdays and dates.",
        "SHIFT_ASSIGNMENT_OVERLAP",
      );
    const skipped = skippedShifts.get(row.employeeId) ?? new Set<string>();
    skipped.add(row.shiftId);
    skippedShifts.set(row.employeeId, skipped);
  }
  const skipped = [...skippedShifts.values()].reduce(
    (count, shifts) => count + shifts.size,
    0,
  );
  const saved = employeeIds.length * shiftIds.length - skipped;
  if (!saved)
    return respond({ saved, skipped } satisfies EmployeeShiftBulkResult);

  const statement = prior
    ? sql(
        raw,
        `UPDATE employee_shift_assignment SET weekdays_mask=?,effective_from=?,effective_to=?,revision=?,
    updated_by_user_id=?,updated_at=CURRENT_TIMESTAMP WHERE business_id=? AND branch_id=? AND id=?`,
        schedule.weekdaysMask,
        schedule.effectiveFrom,
        schedule.effectiveTo,
        newId("rev"),
        actor.userId,
        actor.businessId,
        branch.id,
        prior.id,
      )
    : sql(
        raw,
        `INSERT INTO employee_shift_assignment(id,business_id,branch_id,employee_id,shift_id,shift_name,weekdays_mask,effective_from,effective_to,revision,created_by_user_id,updated_by_user_id)
      SELECT 'esa_' || lower(hex(randomblob(16))),?,?,employee.value->>'id',shift.value->>'id',shift.value->>'name',?,?,?,?,?,?
      FROM json_each(?) employee CROSS JOIN json_each(?) shift
      WHERE shift.value->>'id' NOT IN (SELECT value FROM json_each(employee.value,'$.skipped'))`,
        actor.businessId,
        branch.id,
        schedule.weekdaysMask,
        schedule.effectiveFrom,
        schedule.effectiveTo,
        newId("rev"),
        actor.userId,
        actor.userId,
        JSON.stringify(
          employeeIds.map((id) => ({
            id,
            skipped: [...(skippedShifts.get(id) ?? [])],
          })),
        ),
        JSON.stringify(
          shiftIds.map((shiftId) => ({
            id: shiftId,
            name: templates.get(shiftId)!.name,
          })),
        ),
      );
  await commitAttendance(
    context,
    version,
    [branch.id],
    [statement],
    guard,
    guardArgs,
  );
  return respond(
    bulk ? ({ saved, skipped } satisfies EmployeeShiftBulkResult) : { saved },
    prior ? 200 : 201,
  );
}

export async function adminShiftAssignments(
  request: Request,
  url: URL,
  suffix: string,
  context: AttendanceContext,
) {
  const tail = suffix.slice("/attendance/shift-assignments".length);
  if (request.method === "GET") {
    if (!tail) return listShiftAssignments(url, context);
    if (tail === "/options") return respond(await attendanceOptions(context));
    if (tail === "/people") return leavePeople(url, context, "shift");
  }
  if (!tail && request.method === "POST")
    return saveShiftAssignments(request, url, context);
  if (tail === "/bulk" && request.method === "POST")
    return saveShiftAssignments(request, url, context, undefined, true);
  if (/^\/[a-zA-Z0-9_-]{1,80}$/.test(tail) && request.method === "PATCH")
    return saveShiftAssignments(request, url, context, tail.slice(1));
  return respond({ error: "Method not allowed" }, 405);
}
