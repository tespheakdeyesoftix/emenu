import { attendanceOptions, type AttendanceContext } from "./attendanceAccess";
import {
  listAttendanceDays,
  saveAttendanceDates,
  saveAttendanceDays,
  summarizeAttendance,
} from "./attendanceDays";
import { manageAttendanceShifts } from "./attendanceShiftSettings";
import { adminShiftAssignments } from "./employeeShiftAssignments";
import {
  leaveOptions,
  leavePeople,
  listLeaveRequests,
  reviewLeave,
  submitLeave,
} from "./employeeLeave";
import { missing, requireManager, respond } from "./posApiCore";

const shiftsRoute = /^\/settings\/shifts(?:\/([a-zA-Z0-9_-]{1,80}))?$/;
const leaveDetail = /^\/leave\/([a-zA-Z0-9_-]{1,80})$/;
const assignmentRoot = "/attendance/shift-assignments";

export function attendanceResourcePage(suffix: string) {
  if (suffix === assignmentRoot || suffix.startsWith(`${assignmentRoot}/`))
    return "employeeShiftAssignments" as const;
  if (suffix === "/attendance" || suffix.startsWith("/attendance/"))
    return "employeeAttendance" as const;
  if (suffix === "/leave" || suffix.startsWith("/leave/"))
    return "employeeLeaveRequests" as const;
  if (shiftsRoute.test(suffix) || suffix === "/settings/shift-branches")
    return "employeeShiftSettings" as const;
}

export async function adminAttendance(
  request: Request,
  url: URL,
  suffix: string,
  context: AttendanceContext,
) {
  requireManager(context.actor.role);
  const method = request.method;
  if (suffix === assignmentRoot || suffix.startsWith(`${assignmentRoot}/`))
    return adminShiftAssignments(request, url, suffix, context);
  if (
    (suffix === "/attendance/options" ||
      suffix === "/settings/shift-branches") &&
    method === "GET"
  )
    return respond(await attendanceOptions(context));
  if (suffix === "/attendance" && method === "GET")
    return listAttendanceDays(url, context);
  if (suffix === "/attendance/summary" && method === "GET")
    return summarizeAttendance(url, context);
  if (suffix === "/attendance" && method === "PUT")
    return saveAttendanceDays(request, context, false);
  if (suffix === "/attendance/bulk" && method === "POST")
    return saveAttendanceDays(request, context, true);
  if (suffix === "/attendance/bulk-dates" && method === "POST")
    return saveAttendanceDates(request, context);
  if (suffix === "/leave/options" && method === "GET")
    return leaveOptions(context);
  if (suffix === "/leave/people" && method === "GET")
    return leavePeople(url, context);
  if (suffix === "/leave" && method === "GET")
    return listLeaveRequests(url, context);
  if (suffix === "/leave" && method === "POST")
    return submitLeave(request, context);
  const leave = suffix.match(leaveDetail);
  if (leave && method === "PATCH")
    return reviewLeave(request, context, leave[1]);
  const shifts = suffix.match(shiftsRoute);
  if (shifts) return manageAttendanceShifts(request, url, context, shifts[1]);
  if (
    [
      "/attendance",
      "/attendance/bulk",
      "/attendance/bulk-dates",
      "/attendance/options",
      "/attendance/summary",
      "/leave",
      "/leave/options",
      "/leave/people",
      "/settings/shift-branches",
    ].includes(suffix) ||
    leave
  )
    return respond({ error: "Method not allowed" }, 405);
  missing("Attendance resource");
}
