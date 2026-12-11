import {
  leaveScopes,
  leaveStatuses,
  type LeaveOptions,
  type LeaveRequest,
  type LeaveScope,
} from "../../../shared/employeeAttendance";
import type { EmployeeReference } from "../../../shared/employees";
import {
  attendanceBranches,
  attendanceOptions,
  attendancePage,
  attendanceRevision,
  chooseAttendanceBranch,
  commitAttendance,
  dateValue,
  shiftsIn,
  type AttendanceContext,
} from "./attendanceAccess";
import { readEmployeeSettings } from "./employeeSettings";
import {
  bodyOf,
  choice,
  conflict,
  invalid,
  missing,
  newId,
  optionalText,
  PosError,
  recordId,
  respond,
  sql,
} from "./posApiCore";

const activeAssignments = `SELECT a.branch_id AS id FROM employee_branches a
  JOIN branches b ON b.business_id=a.business_id AND b.id=a.branch_id AND b.is_active=1
  JOIN employee e ON e.business_id=a.business_id AND e.id=a.employee_id AND e.status='active'
  WHERE a.business_id=? AND a.employee_id=?`;

export async function leaveOptions(context: AttendanceContext) {
  const [options, { settings }] = await Promise.all([
    attendanceOptions(context),
    readEmployeeSettings(context.db, context.actor.businessId),
  ]);
  return respond({
    ...options,
    leaveTypes: settings.leaveTypes,
  } satisfies LeaveOptions);
}

export async function leavePeople(
  url: URL,
  context: AttendanceContext,
  selectedScope?: LeaveScope,
) {
  const { raw, actor } = context;
  const scope =
    selectedScope ??
    choice(url.searchParams.get("scope"), "leave scope", leaveScopes);
  const { search, limit, offset } = attendancePage(url);
  const allowed =
    scope === "shift"
      ? [
          (
            await chooseAttendanceBranch(
              context,
              url.searchParams.get("branchId"),
              true,
            )
          ).id,
        ]
      : (await attendanceBranches(context))
          .filter((branch) => branch.isActive)
          .map((branch) => branch.id);
  const query = `SELECT e.id,e.employee_name AS name,e.employee_code AS code FROM employee e
    WHERE e.business_id=? AND e.status='active' AND (e.employee_name LIKE ? ESCAPE '\\' OR e.employee_code LIKE ? ESCAPE '\\')
    AND EXISTS (SELECT 1 FROM employee_branches eb WHERE eb.business_id=e.business_id AND eb.employee_id=e.id AND eb.branch_id IN (SELECT value FROM json_each(?)))
    ${
      scope === "full_day"
        ? `AND NOT EXISTS (SELECT 1 FROM employee_branches eb JOIN branches b ON b.business_id=eb.business_id AND b.id=eb.branch_id
      WHERE eb.business_id=e.business_id AND eb.employee_id=e.id AND b.is_active=1 AND eb.branch_id NOT IN (SELECT value FROM json_each(?)))`
        : ""
    }
    ORDER BY e.employee_name COLLATE NOCASE,e.id LIMIT ? OFFSET ?`;
  const branches = JSON.stringify(allowed);
  const { results } = await sql(
    raw,
    query,
    actor.businessId,
    search,
    search,
    branches,
    ...(scope === "full_day" ? [branches] : []),
    limit + 1,
    offset,
  ).all<EmployeeReference>();
  return respond({
    employees: results.slice(0, limit),
    hasMore: results.length > limit,
  });
}

const leaveColumns = `r.id,r.revision,r.scope,r.from_date AS fromDate,r.to_date AS toDate,r.shift_id AS shiftId,r.shift_name AS shiftName,
  r.leave_type_id AS leaveTypeId,r.reason,r.status,r.requested_by_user_id AS requestedByUserId,
  r.reviewed_by_user_id AS reviewedByUserId,r.reviewed_at AS reviewedAt,r.review_note AS reviewNote,
  r.cancelled_by_user_id AS cancelledByUserId,r.cancelled_at AS cancelledAt,r.cancellation_note AS cancellationNote,r.created_at AS createdAt,
  json_object('id',e.id,'name',e.employee_name,'code',e.employee_code) AS employeeJson,
  (SELECT json_group_array(json_object('id',b.id,'name',b.name) ORDER BY b.name,b.id)
    FROM leave_request_branches s JOIN branches b ON b.business_id=s.business_id AND b.id=s.branch_id
    WHERE s.business_id=r.business_id AND s.leave_request_id=r.id) AS branchesJson`;
const leaveAccess = `EXISTS (SELECT 1 FROM leave_request_branches s WHERE s.business_id=r.business_id AND s.leave_request_id=r.id)
  AND NOT EXISTS (SELECT 1 FROM leave_request_branches s WHERE s.business_id=r.business_id AND s.leave_request_id=r.id
    AND s.branch_id NOT IN (SELECT value FROM json_each(?)))`;
type StoredLeave = Omit<LeaveRequest, "employee" | "branches"> & {
  employeeJson: string;
  branchesJson: string;
};
function leaveView({
  employeeJson,
  branchesJson,
  ...leave
}: StoredLeave): LeaveRequest {
  return {
    ...leave,
    employee: JSON.parse(employeeJson),
    branches: JSON.parse(branchesJson),
  };
}

export async function listLeaveRequests(url: URL, context: AttendanceContext) {
  const { raw, actor } = context;
  const { search, page, limit, offset } = attendancePage(url);
  const status = url.searchParams.get("status");
  if (status) choice(status, "leave status", leaveStatuses);
  const branchId = url.searchParams.get("branchId") || null;
  const allowed = (await attendanceBranches(context)).map(
    (branch) => branch.id,
  );
  if (branchId && !allowed.includes(branchId)) missing("Branch");
  const where = `FROM leave_request r JOIN employee e ON e.business_id=r.business_id AND e.id=r.employee_id
    WHERE r.business_id=? AND ${leaveAccess} AND (? IS NULL OR r.status=?)
    AND (? IS NULL OR EXISTS (SELECT 1 FROM leave_request_branches s
      WHERE s.business_id=r.business_id AND s.leave_request_id=r.id AND s.branch_id=?))
    AND (e.employee_name LIKE ? ESCAPE '\\' OR e.employee_code LIKE ? ESCAPE '\\')`;
  const bindings = [
    actor.businessId,
    JSON.stringify(allowed),
    status || null,
    status || null,
    branchId,
    branchId,
    search,
    search,
  ];
  const countQuery = sql(raw, `SELECT count(*) AS total ${where}`, ...bindings);
  if (url.searchParams.get("countOnly") === "1") {
    const total = await countQuery.first<number>("total");
    return respond({ total: total ?? 0 });
  }
  const [listed, count] = await raw.batch([
    sql(
      raw,
      `SELECT ${leaveColumns} ${where} ORDER BY r.created_at DESC,r.id DESC LIMIT ? OFFSET ?`,
      ...bindings,
      limit,
      offset,
    ),
    countQuery,
  ]);
  const [{ total }] = count.results as { total: number }[];
  return respond({
    requests: (listed.results as StoredLeave[]).map(leaveView),
    page,
    total,
  });
}

export async function submitLeave(
  request: Request,
  context: AttendanceContext,
) {
  const { raw, actor } = context;
  const body = await bodyOf(request);
  const revision = await attendanceRevision(context);
  const employeeId = recordId(body.employeeId, "employee");
  const scope = choice(body.scope, "leave scope", leaveScopes);
  const fromDate = dateValue(body.fromDate, "leave start date");
  const toDate =
    scope === "shift" ? fromDate : dateValue(body.toDate, "leave end date");
  if (
    toDate < fromDate ||
    (scope === "shift" && body.toDate && body.toDate !== fromDate)
  )
    invalid("Invalid leave date range.");
  const reason = optionalText(body.reason, "leave reason");
  const leaveTypeId = body.leaveTypeId
    ? recordId(body.leaveTypeId, "leave type")
    : null;
  const [{ results: assignments }, { settings, encoded }, branches] =
    await Promise.all([
      sql(raw, activeAssignments, actor.businessId, employeeId).all<{
        id: string;
      }>(),
      readEmployeeSettings(raw, actor.businessId),
      attendanceBranches(context),
    ]);
  if (
    leaveTypeId &&
    !settings.leaveTypes.some(
      (item) => item.id === leaveTypeId && item.isActive,
    )
  )
    invalid("Select an active leave type.");
  const eligible = branches.filter((branch) => branch.isActive);
  const activeIds = assignments.map((assignment) => assignment.id);
  let branchIds = activeIds;
  let shiftId: string | null = null;
  let shiftName: string | null = null;
  let config = "employee_settings_json=?";
  const configArgs: unknown[] = [encoded];
  if (scope === "shift") {
    const branch = await chooseAttendanceBranch(context, body.branchId, true);
    if (!activeIds.includes(branch.id))
      missing("Employee assignment at this branch");
    const template = shiftsIn(branch.encoded).find(
      (shift) => shift.isActive && shift.id === body.shiftId,
    );
    if (!template) invalid("Select an active shift from this branch.");
    branchIds = [branch.id];
    shiftId = template.id;
    shiftName = template.name;
    config += ` AND EXISTS (SELECT 1 FROM branches b WHERE b.business_id=businesses.id AND b.id=? AND b.attendance_settings_json=?)`;
    configArgs.push(branch.id, branch.encoded);
  } else {
    if (!activeIds.some((id) => eligible.some((branch) => branch.id === id)))
      missing("Employee");
    if (activeIds.some((id) => !eligible.some((branch) => branch.id === id)))
      throw new PosError(
        403,
        "FORBIDDEN",
        "Full-day leave requires access to every affected branch.",
      );
  }
  const assignmentsJson = JSON.stringify(branchIds);
  const id = newId("leave");
  await commitAttendance(
    context,
    revision,
    branchIds,
    [
      sql(
        raw,
        `INSERT INTO leave_request(id,business_id,employee_id,scope,from_date,to_date,shift_id,shift_name,leave_type_id,reason,status,requested_by_user_id,revision)
      VALUES (?,?,?,?,?,?,?,?,?,?,'pending',?,?)`,
        id,
        actor.businessId,
        employeeId,
        scope,
        fromDate,
        toDate,
        shiftId,
        shiftName,
        leaveTypeId,
        reason,
        actor.userId,
        newId("rev"),
      ),
      sql(
        raw,
        `INSERT INTO leave_request_branches(business_id,leave_request_id,branch_id) SELECT ?,?,value FROM json_each(?)`,
        actor.businessId,
        id,
        assignmentsJson,
      ),
    ],
    `${config} AND NOT EXISTS (SELECT value FROM json_each(?) EXCEPT ${activeAssignments})
    ${scope === "full_day" ? `AND NOT EXISTS (${activeAssignments} EXCEPT SELECT value FROM json_each(?))` : ""}`,
    [
      ...configArgs,
      assignmentsJson,
      actor.businessId,
      employeeId,
      ...(scope === "full_day"
        ? [actor.businessId, employeeId, assignmentsJson]
        : []),
    ],
  );
  return respond({ id }, 201);
}

export async function reviewLeave(
  request: Request,
  context: AttendanceContext,
  id: string,
) {
  const { raw, actor } = context;
  const body = await bodyOf(request);
  const attendanceVersion = await attendanceRevision(context);
  const allowed = (await attendanceBranches(context)).map(
    (branch) => branch.id,
  );
  const stored = await sql(
    raw,
    `SELECT ${leaveColumns} FROM leave_request r JOIN employee e ON e.business_id=r.business_id AND e.id=r.employee_id
    WHERE r.business_id=? AND r.id=? AND ${leaveAccess}`,
    actor.businessId,
    id,
    JSON.stringify(allowed),
  ).first<StoredLeave>();
  if (!stored) missing("Leave request");
  if (stored.revision !== body.revision)
    conflict("This leave request changed. Refresh and try again.");
  const leave = leaveView(stored);
  const branchIds = leave.branches.map((branch) => branch.id);
  const status = choice(body.status, "leave decision", [
    "approved",
    "rejected",
    "cancelled",
  ] as const);
  const note = optionalText(body.note, "decision note");
  if (
    leave.status !== "pending" &&
    !(status === "cancelled" && leave.status === "approved")
  )
    conflict("This leave request can no longer be changed.");
  if (status === "approved") {
    const ids = JSON.stringify(branchIds);
    const [overlap, marks] = await raw.batch([
      sql(
        raw,
        `SELECT 1 FROM leave_request r JOIN leave_request_branches b ON b.business_id=r.business_id AND b.leave_request_id=r.id
        WHERE r.business_id=? AND r.employee_id=? AND r.status='approved' AND r.from_date<=? AND r.to_date>=?
        AND b.branch_id IN (SELECT value FROM json_each(?)) AND (? IS NULL OR r.shift_id IS NULL OR r.shift_id=?) LIMIT 1`,
        actor.businessId,
        leave.employee.id,
        leave.toDate,
        leave.fromDate,
        ids,
        leave.shiftId,
        leave.shiftId,
      ),
      sql(
        raw,
        `SELECT 1 FROM attendance a WHERE a.business_id=? AND a.employee_id=? AND a.work_date BETWEEN ? AND ?
        AND a.branch_id IN (SELECT value FROM json_each(?)) AND (a.day_off=1 OR EXISTS (
          SELECT 1 FROM attendance_shift s WHERE s.business_id=a.business_id AND s.attendance_id=a.id AND s.is_recorded=1
          AND (s.status='present' OR s.day_off=1) AND (? IS NULL OR s.shift_id=?))) LIMIT 1`,
        actor.businessId,
        leave.employee.id,
        leave.fromDate,
        leave.toDate,
        ids,
        leave.shiftId,
        leave.shiftId,
      ),
    ]);
    if (overlap.results.length)
      conflict(
        "An approved leave request already covers this assignment and date.",
      );
    if (marks.results.length)
      conflict(
        "Resolve existing Present or Day Off marks before approving this leave request.",
      );
  }
  const audit =
    status === "cancelled"
      ? "cancelled_by_user_id=?,cancelled_at=CURRENT_TIMESTAMP,cancellation_note=?"
      : "reviewed_by_user_id=?,reviewed_at=CURRENT_TIMESTAMP,review_note=?";
  await commitAttendance(context, attendanceVersion, branchIds, [
    sql(
      raw,
      `UPDATE leave_request SET status=?,revision=?,${audit} WHERE business_id=? AND id=?`,
      status,
      newId("rev"),
      actor.userId,
      note,
      actor.businessId,
      id,
    ),
  ]);
  return respond({ status });
}
