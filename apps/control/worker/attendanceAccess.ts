import {
  addBookingDays,
  bookingDateAt,
  validBookingDate,
} from "../../../shared/booking";
import type {
  AttendanceOptions,
  ShiftTemplate,
} from "../../../shared/employeeAttendance";
import type { EmployeeBranch } from "../../../shared/employees";
import type { EmployeeActor } from "./employeeRecords";
import {
  conflict,
  invalid,
  missing,
  pagination,
  PosError,
  recordId,
  sql,
} from "./posApiCore";

export type AttendanceActor = EmployeeActor & {
  timezone: string;
  role: string;
};
export type AttendanceContext = {
  db: D1Database;
  raw: D1Database;
  actor: AttendanceActor;
  readOnly: boolean;
};
export type AttendanceBranch = EmployeeBranch & { encoded: string };

export const dateValue = (value: unknown, label = "work date") => {
  if (typeof value !== "string" || !validBookingDate(value))
    invalid(`Invalid ${label}`);
  return value;
};

export const timeValue = (value: unknown) => {
  if (typeof value !== "string" || !/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(value))
    invalid("Invalid shift time");
  return value;
};

export const nextDate = (date: string) => addBookingDays(date, 1);

export const shiftsIn = (encoded: string): ShiftTemplate[] =>
  JSON.parse(encoded).shifts ?? [];

export async function attendanceBranches({ db, actor }: AttendanceContext) {
  const { results } = await sql(
    db,
    `SELECT id,name,is_active AS isActive,attendance_settings_json AS encoded
    FROM branches WHERE business_id=? ORDER BY is_active DESC,is_default DESC,name COLLATE NOCASE,id`,
    actor.businessId,
  ).all<AttendanceBranch>();
  return results;
}

export async function attendanceOptions(
  context: AttendanceContext,
): Promise<AttendanceOptions> {
  const timezone = context.actor.timezone;
  return {
    timezone,
    today: bookingDateAt(Date.now(), timezone),
    branches: (await attendanceBranches(context)).map(
      ({ encoded, ...branch }) => ({ ...branch, shifts: shiftsIn(encoded) }),
    ),
  };
}

export async function chooseAttendanceBranch(
  context: AttendanceContext,
  value: unknown,
  activeOnly = false,
) {
  const branches = (await attendanceBranches(context)).filter(
    (branch) => !activeOnly || branch.isActive,
  );
  if ((value == null || value === "") && branches.length === 1)
    return branches[0];
  const id = recordId(value, "branch");
  const branch = branches.find((item) => item.id === id);
  if (!branch) missing("Branch");
  return branch;
}

export function attendancePage(url: URL) {
  const { page, limit, offset } = pagination(url);
  const query = (url.searchParams.get("q") ?? "")
    .trim()
    .slice(0, 120)
    .replace(/[\\%_]/g, "\\$&");
  return { page, limit, offset, search: `%${query}%` };
}

export function attendanceRevision({ raw, actor }: AttendanceContext) {
  return sql(
    raw,
    "SELECT attendance_revision FROM businesses WHERE id=?",
    actor.businessId,
  ).first<number>("attendance_revision");
}

export const attendanceGrant = (
  branch: string,
) => `(m.role='owner' OR m.branch_access_restricted=0 OR EXISTS (
  SELECT 1 FROM user_branch_grants g WHERE g.business_id=m.business_id AND g.user_id=m.user_id AND g.branch_id=${branch}))`;

// The first statement aborts the complete D1 batch on a concurrent write or grant change.
export async function commitAttendance(
  { raw, actor }: AttendanceContext,
  revision: number | null,
  branches: string[],
  statements: D1PreparedStatement[],
  extra = "1",
  bindings: unknown[] = [],
) {
  if (!branches.length) invalid("A branch is required");
  const guard = sql(
    raw,
    `UPDATE businesses SET attendance_revision=CASE WHEN attendance_revision=? AND EXISTS (
    SELECT 1 FROM memberships m WHERE m.business_id=businesses.id AND m.user_id=? AND m.role IN ('owner','manager')
      AND NOT EXISTS (SELECT 1 FROM json_each(?) scope WHERE NOT ${attendanceGrant("scope.value")})
  ) AND (${extra}) THEN attendance_revision+1 ELSE NULL END WHERE id=?`,
    revision,
    actor.userId,
    JSON.stringify(branches),
    ...bindings,
    actor.businessId,
  );
  try {
    await raw.batch([guard, ...statements]);
  } catch (error) {
    if (String(error).includes("businesses.attendance_revision"))
      conflict(
        "Attendance, settings or your access changed. Refresh and try again.",
      );
    throw error;
  }
}

export function requireAttendanceOwner(actor: AttendanceActor) {
  if (actor.role !== "owner")
    throw new PosError(
      403,
      "FORBIDDEN",
      "Only owners can manage shift settings",
    );
}
